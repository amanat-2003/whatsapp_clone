import { describe, expect, it } from "vitest";
import { writeFileSync } from "fs";
import { nextOccurrence } from "../src/recurrence";
import { directMessageWrites, groupMessageWrites, toUserMap } from "../src/deliver";

const PK = "Asia/Karachi";
const iso = (d: Date | null) => d?.toISOString() ?? null;

describe("nextOccurrence", () => {
  it("one-off has no next", () => expect(nextOccurrence(new Date(), "none", PK, new Date())).toBeNull());
  it("daily keeps wall-clock time", () => {
    const a = new Date("2026-12-07T04:00:00Z");
    expect(iso(nextOccurrence(a, "daily", PK, a, a))).toBe("2026-12-08T04:00:00.000Z");
  });
  it("weekly Mon/Wed/Fri", () => {
    const a = new Date("2026-12-07T04:00:00Z"); // Monday 09:00 Karachi
    const wed = nextOccurrence(a, "weekly", PK, a, a, [1, 3, 5])!;
    expect(iso(wed)).toBe("2026-12-09T04:00:00.000Z");
    expect(iso(nextOccurrence(a, "weekly", PK, wed, wed, [1, 3, 5]))).toBe("2026-12-11T04:00:00.000Z");
  });
  it("monthly clamps to month end", () => {
    const a = new Date("2026-01-31T04:00:00Z");
    const feb = nextOccurrence(a, "monthly", PK, a, a)!;
    expect(iso(feb)).toBe("2026-02-28T04:00:00.000Z");
    expect(iso(nextOccurrence(a, "monthly", PK, feb, feb))).toBe("2026-03-31T04:00:00.000Z");
  });
  it("daylight saving (New York)", () => {
    const a = new Date("2026-10-31T13:00:00Z");
    expect(iso(nextOccurrence(a, "daily", "America/New_York", a, a))).toBe("2026-11-01T14:00:00.000Z");
  });
  it("skips missed occurrences after downtime", () => {
    const a = new Date("2026-12-01T04:00:00Z");
    expect(iso(nextOccurrence(a, "daily", PK, a, new Date("2026-12-05T10:00:00Z")))).toBe("2026-12-06T04:00:00.000Z");
  });
  it("fixed-offset fallback zone works", () => {
    const a = new Date("2026-12-07T04:00:00Z");
    expect(iso(nextOccurrence(a, "daily", "UTC+05:00", a, a))).toBe("2026-12-08T04:00:00.000Z");
  });
});

describe("message writes match the app's format", () => {
  const sender = toUserMap("A", { uid: "A", name: "Warda", phoneNumber: "+923001234567", profilePic: "p1", isOnline: true, groupsId: ["g1"] });
  const receiver = toUserMap("B", { name: "Rahima", phoneNumber: "+923007654321", profilePic: "p2" }); // missing fields

  it("normalises incomplete user documents", () => {
    expect(receiver).toEqual({ uid: "B", name: "Rahima", phoneNumber: "+923007654321", profilePic: "p2", isOnline: false, groupsId: [] });
  });

  it("writes both message copies and both chat-list entries", () => {
    const w = directMessageWrites("Hello", sender, receiver, 1765000000000, "m1");
    expect(w.map((x) => x.path)).toEqual([
      "users/A/chats/B", "users/B/chats/A", "users/A/chats/B/messages/m1", "users/B/chats/A/messages/m1",
    ]);
    expect(w[0].data).toMatchObject({ name: "Rahima", contactId: "B", profilePic: "p2" });
    expect(w[1].data).toMatchObject({ name: "Warda", contactId: "A", profilePic: "p1" });
    // Hand the JSON to the Dart check (test/dart_compat), which parses it with the app's own models.
    writeFileSync("/tmp/scheduler_writes.json", JSON.stringify({
      direct: w, group: groupMessageWrites("Hi all", sender, "g1", 1765000000000, "m2"),
    }));
  });

  it("group message updates the group and adds the message", () => {
    const w = groupMessageWrites("Hi all", sender, "g1", 1765000000000, "m2");
    expect(w[0]).toMatchObject({ path: "groups/g1", merge: true });
    expect(w[0].data).toMatchObject({ lastMessageUserName: "Warda", lastMessageText: "Hi all", lastMessageTime: 1765000000000 });
    expect(w[1].path).toBe("groups/g1/chats/m2");
  });
});
