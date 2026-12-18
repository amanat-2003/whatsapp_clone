// Builds the exact Firestore writes the app itself makes when a user taps Send
// (see lib/features/chat/repository/chat_repository.dart and
//  lib/features/groups/repository/group_repository.dart), so scheduled messages
// look and behave exactly like normal ones.

export interface Write {
  path: string; // document path, e.g. users/A/chats/B/messages/M
  data: Record<string, unknown>;
  merge?: boolean; // true -> update existing fields only
}

/** Same fields as UserModel.toMap() in lib/models/user_model.dart. */
export interface UserMap {
  uid: string;
  name: string;
  phoneNumber: string;
  profilePic: string;
  isOnline: boolean;
  groupsId: string[];
}

/** Normalises a users/{uid} document so the app's UserModel.fromMap never crashes. */
export function toUserMap(uid: string, d: Record<string, unknown> | undefined): UserMap {
  return {
    uid: typeof d?.uid === "string" ? d.uid : uid,
    name: typeof d?.name === "string" ? d.name : "",
    phoneNumber: typeof d?.phoneNumber === "string" ? d.phoneNumber : "",
    profilePic: typeof d?.profilePic === "string" ? d.profilePic : "",
    isOnline: typeof d?.isOnline === "boolean" ? d.isOnline : false,
    groupsId: Array.isArray(d?.groupsId) ? (d!.groupsId as unknown[]).map(String) : [],
  };
}

/** The "no reply" value the app uses (MessageReplyModel with empty fields). */
export const NO_REPLY = { userName: "", userId: "", isMe: true, type: "text", text: "" };

/** One-to-one text message: both message copies + both chat-list entries. */
export function directMessageWrites(
  text: string,
  sender: UserMap,
  receiver: UserMap,
  timeMs: number,
  messageId: string,
): Write[] {
  const message = {
    text,
    time: timeMs,
    messageId,
    isSeen: false,
    senderUserModel: sender,
    receiverUserModel: receiver,
    messageType: "text",
    messageReplyModel: NO_REPLY,
  };
  return [
    {
      path: `users/${sender.uid}/chats/${receiver.uid}`,
      data: { text, time: timeMs, profilePic: receiver.profilePic, name: receiver.name, contactId: receiver.uid },
    },
    {
      path: `users/${receiver.uid}/chats/${sender.uid}`,
      data: { text, time: timeMs, profilePic: sender.profilePic, name: sender.name, contactId: sender.uid },
    },
    { path: `users/${sender.uid}/chats/${receiver.uid}/messages/${messageId}`, data: message },
    { path: `users/${receiver.uid}/chats/${sender.uid}/messages/${messageId}`, data: message },
  ];
}

/** Group text message: the message + the group's "last message" fields. */
export function groupMessageWrites(
  text: string,
  sender: UserMap,
  groupId: string,
  timeMs: number,
  messageId: string,
): Write[] {
  return [
    {
      path: `groups/${groupId}`,
      merge: true,
      data: {
        lastMessageUserId: sender.uid,
        lastMessageUserName: sender.name,
        lastMessageText: text,
        lastMessageTime: timeMs,
      },
    },
    {
      path: `groups/${groupId}/chats/${messageId}`,
      data: {
        text,
        time: timeMs,
        messageId,
        senderUserId: sender.uid,
        senderUserName: sender.name,
        groupId,
        messageType: "text",
        messageReplyModel: NO_REPLY,
      },
    },
  ];
}
