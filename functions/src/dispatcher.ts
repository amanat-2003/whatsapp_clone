import { randomUUID } from "crypto";
import { onSchedule } from "firebase-functions/v2/scheduler";
import * as logger from "firebase-functions/logger";
import {
  DocumentReference,
  FieldValue,
  Firestore,
  getFirestore,
  Timestamp,
} from "firebase-admin/firestore";
import { directMessageWrites, groupMessageWrites, toUserMap, Write } from "./deliver";
import { nextOccurrence, Recurrence } from "./recurrence";

const MAX_ATTEMPTS = 3; // first try + 2 retries
const BATCH_LIMIT = 200; // messages handled per run
const CONCURRENCY = 10; // parallel deliveries
const STALE_MS = 10 * 60_000; // "processing" for 10+ minutes means a run crashed

/** A document in the scheduledMessages collection (written by the app). */
export interface ScheduledDoc {
  senderId: string;
  chatType: "user" | "group";
  targetId: string; // receiver uid or group id
  targetName?: string;
  text: string;
  sendAt: Timestamp;
  occurrenceAt?: Timestamp;
  anchorAt?: Timestamp;
  recurrence: Recurrence;
  weekdays?: number[];
  timezone?: string;
  status: string;
  attempts?: number;
  sentCount?: number;
}

export const dispatchScheduledMessages = onSchedule(
  { schedule: "every 1 minutes", timeZone: "UTC", retryCount: 0, timeoutSeconds: 300, memory: "256MiB" },
  async () => {
    const db = getFirestore();
    await recoverStale(db);

    const due = await db
      .collection("scheduledMessages")
      .where("status", "==", "pending")
      .where("sendAt", "<=", Timestamp.now())
      .orderBy("sendAt")
      .limit(BATCH_LIMIT)
      .get();
    if (due.empty) return;

    logger.info(`Delivering ${due.size} scheduled message(s)`);
    for (let i = 0; i < due.docs.length; i += CONCURRENCY) {
      await Promise.all(
        due.docs.slice(i, i + CONCURRENCY).map((d) =>
          processOne(db, d.ref).catch((e) => logger.error("processOne crashed", { id: d.id, e })),
        ),
      );
    }
  },
);

/**
 * A message stuck in "processing" was never delivered: delivery and the status change
 * are committed together in one batch, so if the batch had committed it would not be
 * "processing" any more. It is therefore safe to put it back in the queue.
 */
async function recoverStale(db: Firestore): Promise<void> {
  const stale = await db
    .collection("scheduledMessages")
    .where("status", "==", "processing")
    .where("lockedAt", "<=", Timestamp.fromMillis(Date.now() - STALE_MS))
    .limit(100)
    .get();
  await Promise.all(stale.docs.map((d) => d.ref.update({ status: "pending", lockedAt: FieldValue.delete() })));
  if (!stale.empty) logger.warn(`Re-queued ${stale.size} stuck message(s)`);
}

/** Atomically flips pending -> processing so overlapping runs never send twice. */
async function claim(db: Firestore, ref: DocumentReference): Promise<ScheduledDoc | null> {
  return db.runTransaction(async (tx) => {
    const d = (await tx.get(ref)).data() as ScheduledDoc | undefined;
    if (!d || d.status !== "pending" || d.sendAt.toMillis() > Date.now()) return null;
    tx.update(ref, { status: "processing", lockedAt: FieldValue.serverTimestamp() });
    return d;
  });
}

async function processOne(db: Firestore, ref: DocumentReference): Promise<void> {
  const msg = await claim(db, ref);
  if (!msg) return;

  try {
    const writes = await buildWrites(db, msg);
    if (typeof writes === "string") {
      await finish(db, ref, msg, [], writes); // permanent problem, e.g. left the group
      return;
    }
    await finish(db, ref, msg, writes, null);
  } catch (err) {
    const attempts = (msg.attempts ?? 0) + 1;
    const reason = err instanceof Error ? err.message : String(err);
    if (attempts < MAX_ATTEMPTS) {
      logger.warn("Will retry", { id: ref.id, attempts, reason });
      await ref.update({
        status: "pending",
        attempts,
        lastError: reason,
        sendAt: Timestamp.fromMillis(Date.now() + 2 ** attempts * 60_000), // 2 min, then 4 min
        lockedAt: FieldValue.delete(),
      });
    } else {
      await finish(db, ref, msg, [], reason);
    }
  }
}

/** Returns the writes for this message, or a reason string when it can't be sent. */
async function buildWrites(db: Firestore, msg: ScheduledDoc): Promise<Write[] | string> {
  const senderDoc = await db.collection("users").doc(msg.senderId).get();
  if (!senderDoc.exists) return "Your account no longer exists.";
  const sender = toUserMap(msg.senderId, senderDoc.data());
  const time = Date.now();
  const messageId = randomUUID();

  if (msg.chatType === "group") {
    const group = await db.collection("groups").doc(msg.targetId).get();
    if (!group.exists) return "This group no longer exists.";
    const members = (group.get("groupMembersIds") as string[] | undefined) ?? [];
    if (!members.includes(msg.senderId)) return "You are no longer a member of this group.";
    return groupMessageWrites(msg.text, sender, msg.targetId, time, messageId);
  }

  const receiverDoc = await db.collection("users").doc(msg.targetId).get();
  if (!receiverDoc.exists) return "This contact is no longer on the app.";
  return directMessageWrites(msg.text, sender, toUserMap(msg.targetId, receiverDoc.data()), time, messageId);
}

/**
 * Commits the message writes AND the schedule's new state in ONE batch:
 * either both happen or neither does, so a message is never sent twice or lost.
 */
async function finish(
  db: Firestore,
  ref: DocumentReference,
  msg: ScheduledDoc,
  writes: Write[],
  failure: string | null,
): Promise<void> {
  const batch = db.batch();
  for (const w of writes) {
    if (w.merge) batch.set(db.doc(w.path), w.data, { merge: true });
    else batch.set(db.doc(w.path), w.data);
  }

  if (failure) {
    batch.update(ref, {
      status: "failed",
      lastError: failure,
      lockedAt: FieldValue.delete(),
      updatedAt: FieldValue.serverTimestamp(),
    });
  } else {
    const occurrence = (msg.occurrenceAt ?? msg.sendAt).toDate();
    const anchor = (msg.anchorAt ?? msg.sendAt).toDate();
    const next = nextOccurrence(anchor, msg.recurrence, msg.timezone ?? "UTC", occurrence, new Date(), msg.weekdays ?? []);
    const common = {
      attempts: 0,
      lastError: FieldValue.delete(),
      lockedAt: FieldValue.delete(),
      lastSentAt: FieldValue.serverTimestamp(),
      sentCount: FieldValue.increment(1),
      updatedAt: FieldValue.serverTimestamp(),
    };
    batch.update(
      ref,
      next
        ? { ...common, status: "pending", sendAt: Timestamp.fromDate(next), occurrenceAt: Timestamp.fromDate(next) }
        : { ...common, status: "sent" },
    );
  }
  await batch.commit();
}
