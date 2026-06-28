const { onDocumentCreated } = require("firebase-functions/v2/firestore");
const { onSchedule } = require("firebase-functions/v2/scheduler");
const { onCall } = require("firebase-functions/v2/https");
const { setGlobalOptions } = require("firebase-functions/v2");
const admin = require("firebase-admin");

admin.initializeApp();

setGlobalOptions({ region: "asia-south1" });

// ─────────────────────────────────────────────────────────────────────────────
// HELPERS
// ─────────────────────────────────────────────────────────────────────────────

async function sendToAllUsers({ title, body, data = {} }) {
  const usersSnapshot = await admin.firestore().collection("users").get();

  const tokens = [];
  usersSnapshot.forEach((doc) => {
    const token = doc.data().fcmToken;
    if (token) tokens.push(token);
  });

  if (tokens.length === 0) {
    console.log("No tokens found");
    return;
  }

  await admin.messaging().sendEachForMulticast({
    tokens,
    data,
    notification: { title, body },
    android: {
      priority: "high",
      notification: {
        channelId: "high_importance_channel",
        priority: "high",
        defaultSound: true,
        defaultVibrateTimings: true,
      },
    },
    apns: {
      payload: {
        aps: {
          sound: "default",
          badge: 1,
        },
      },
    },
  });

  console.log(`Notifications sent to ${tokens.length} users`);
}

async function sendToTokens(tokens, { title, body, data = {} }) {
  if (!tokens || tokens.length === 0) return;

  await admin.messaging().sendEachForMulticast({
    tokens,
    data,
    notification: { title, body },
    android: {
      priority: "high",
      notification: {
        channelId: "high_importance_channel",
        priority: "high",
        defaultSound: true,
        defaultVibrateTimings: true,
      },
    },
    apns: {
      payload: {
        aps: {
          sound: "default",
          badge: 1,
        },
      },
    },
  });
}

function getIstDateString(offsetDays = 0) {
  const now = new Date();

  const formatter = new Intl.DateTimeFormat("en-CA", {
    timeZone: "Asia/Kolkata",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  });

  const parts = formatter.formatToParts(now);
  const year = parts.find(p => p.type === "year").value;
  const month = parts.find(p => p.type === "month").value;
  const day = parts.find(p => p.type === "day").value;

  const date = new Date(`${year}-${month}-${day}`);
  date.setDate(date.getDate() + offsetDays);

  return date.toISOString().slice(0, 10);
}

async function commitBatch(db, operations) {
  const BATCH_LIMIT = 450;

  for (let i = 0; i < operations.length; i += BATCH_LIMIT) {
    const batch = db.batch();
    operations.slice(i, i + BATCH_LIMIT).forEach((op) => op(batch));
    await batch.commit();
  }
}

function addUserAttendanceRecords(attendance, userDoc, toDelete) {
  const data = userDoc.data();
  const userName = data.name || data.email || "Member";

  attendance.set(userDoc.id, {
    memberId: userDoc.id,
    userId: userDoc.id,
    memberName: userName,
    isFamilyMember: false,
  });

  const familyMembers = Array.isArray(data.familyMembers)
    ? data.familyMembers
    : [];

  if (data.isFamily !== true) {
    familyMembers.forEach((member) => {
      if (!member?.id) return;
      const memberId = `${userDoc.id}_${member.id}`;
      toDelete.push(memberId);
    });
    return;
  }

  familyMembers.forEach((member) => {
    if (!member?.id) return;

    const memberId = `${userDoc.id}_${member.id}`;

    attendance.set(memberId, {
      memberId,
      userId: userDoc.id,
      familyMemberId: member.id,
      memberName: member.name || "Family member",
      isFamilyMember: true,
    });
  });
}

async function archiveAttendanceOnly() {
  const db = admin.firestore();
  const attendanceDate = getIstDateString(0);

  console.log(`Processing attendance for ${attendanceDate}`);

  const [usersSnap, homeworkSnap, instructionSnap] = await Promise.all([
    db.collection("users").get(),
    db.collection("member_homework").get(),
    db.collection("instruction_status").get(),
  ]);

  const attendance = new Map();
  const toDelete = [];

  usersSnap.docs.forEach((doc) => {
    addUserAttendanceRecords(attendance, doc, toDelete);
  });

  homeworkSnap.docs.forEach((doc) => {
    const data = doc.data();
    const current = attendance.get(doc.id);
    if (!current) return;

    attendance.set(doc.id, {
      ...current,
      homeworkCompleted: data.completed === true,
    });
  });

  instructionSnap.docs.forEach((doc) => {
    const data = doc.data();
    const current = attendance.get(doc.id);
    if (!current) return;

    attendance.set(doc.id, {
      ...current,
      gotInstruction: data.gotInstruction === true,
      instructionCompleted: data.completed === true,
    });
  });

  const attendanceDateRef = db.collection("daily_attendance").doc(attendanceDate);
  const operations = [];

  attendance.forEach((record, memberId) => {
    const ref = attendanceDateRef.collection("records").doc(memberId);
    operations.push((batch) => batch.set(ref, record, { merge: true }));
  });

  toDelete.forEach((memberId) => {
    const ref = attendanceDateRef.collection("records").doc(memberId);
    operations.push((batch) => batch.delete(ref));
  });

  await commitBatch(db, operations);

  console.log(`Attendance stored: ${attendance.size}, Deleted: ${toDelete.length}`);
}

async function archiveDailyAttendanceAndReset() {
  const db = admin.firestore();

  await archiveAttendanceOnly();

  const homeworkSnap = await db.collection("member_homework").get();
  const instructionSnap = await db.collection("instruction_status").get();

  await commitBatch(
    db,
    homeworkSnap.docs.map((doc) => (batch) =>
      batch.update(doc.ref, { completed: false })
    )
  );

  await commitBatch(
    db,
    instructionSnap.docs.map((doc) => (batch) =>
      batch.update(doc.ref, { completed: false })
    )
  );

  console.log("Reset complete");
}

// ─────────────────────────────────────────────────────────────────────────────
// 🔔 1. BIBLE VERSE NOTIFICATION
// ─────────────────────────────────────────────────────────────────────────────

exports.sendVerseNotification = onDocumentCreated(
  "daily_messages/{id}",
  async (event) => {
    const data = event.data?.data();
    if (!data) return;

    const verse = data.text || "New Bible verse";

    await sendToAllUsers({
      title: "New Bible Verse",
      body: verse.substring(0, 100),
      data: { route: "daily_verse" },
    });
  }
);

// ─────────────────────────────────────────────────────────────────────────────
// 🔔 2. ANNOUNCEMENT / MESSAGE NOTIFICATION
// ─────────────────────────────────────────────────────────────────────────────

exports.sendAnnouncementNotification = onDocumentCreated(
  "group_chat/{messageId}",
  async (event) => {
    const data = event.data?.data();
    if (!data) return;

    if (data.senderId !== "__pastor__") return;

    const isAnnouncement = data.isAnnouncement === true;
    const msgType = data.type || "text";

    let body;
    if (msgType === "image") {
      body = data.text ? `📷 ${data.text}` : "📷 Pastor shared a photo";
    } else if (msgType === "voice") {
      body = "🎤 Pastor sent a voice message";
    } else if (msgType === "rsvp") {
      body = `📅 ${data.text || "Pastor created an event — RSVP now!"}`;
    } else {
      body = (data.text || "Pastor sent a message").substring(0, 100);
    }

    const title = isAnnouncement
      ? "📢 New Announcement"
      : "💬 New Message from Pastor";

    const route = msgType === "rsvp" ? "events" : "group_chat";

    await sendToAllUsers({ title, body, data: { route } });

    console.log(`Announcement notification sent — type: ${msgType}, isAnnouncement: ${isAnnouncement}`);
  }
);

// ─────────────────────────────────────────────────────────────────────────────
// 🔔 3. YOUTH WORD NOTIFICATION
// ─────────────────────────────────────────────────────────────────────────────

exports.sendYouthWordNotification = onDocumentCreated(
  "youth_words/{id}",
  async (event) => {
    const data = event.data?.data();
    if (!data) return;

    const hasImage = !!data.imageUrl;
    const text = (data.text || "").trim();

    let body;
    if (text && hasImage) {
      body = `📷 ${text.substring(0, 90)}`;
    } else if (hasImage) {
      body = "📷 Pastor shared an image";
    } else {
      body = text.substring(0, 100) || "Pastor shared a new word";
    }

    await sendToAllUsers({
      title: "✝️ New Youth Word",
      body,
      data: { route: "youth_words" },
    });

    console.log(`Youth word notification sent — hasImage: ${hasImage}`);
  }
);

// ─────────────────────────────────────────────────────────────────────────────
// ⏰ 4. HOMEWORK REMINDER — 10:00 PM IST
// ─────────────────────────────────────────────────────────────────────────────

exports.sendHomeworkReminder = onSchedule({
  schedule: "15 20 * * *",
  timeZone: "Asia/Kolkata",
}, async () => {
  const db = admin.firestore();

  const usersSnap = await db.collection("users").get();
  const homeworkSnap = await db.collection("member_homework").get();

  const homeworkMap = new Map();
  homeworkSnap.docs.forEach((doc) => {
    homeworkMap.set(doc.id, doc.data().completed === true);
  });

  const pendingTokens = [];

  usersSnap.docs.forEach((doc) => {
    const token = doc.data().fcmToken;
    if (!token) return;

    const completed = homeworkMap.get(doc.id);
    if (!completed) {
      pendingTokens.push(token);
    }
  });

  if (pendingTokens.length === 0) {
    console.log("Everyone completed homework! No reminder needed.");
    return;
  }

  await sendToTokens(pendingTokens, {
    title: "📖 Forgot to do your homework today?",
    body: "Forgot to do your homework today\nlets do it",
    data: { route: "homework" },
  });

  console.log(`Homework reminder sent to ${pendingTokens.length} members`);
});

// ─────────────────────────────────────────────────────────────────────────────
// ⏰ 5. FULL RESET — Midnight IST
// ─────────────────────────────────────────────────────────────────────────────

exports.resetDailyStatus = onSchedule({
  schedule: "0 0 * * *",
  timeZone: "Asia/Kolkata",
}, async () => {
  await archiveDailyAttendanceAndReset();
});

// ─────────────────────────────────────────────────────────────────────────────
// 👥 6. USER COMPARISON
// ─────────────────────────────────────────────────────────────────────────────

exports.getUserComparison = onCall(async (request) => {
  const db = admin.firestore();

  const authResult = await admin.auth().listUsers();
  const authUsers = authResult.users.map((u) => ({
    uid: u.uid,
    name: u.displayName || "No Name",
    email: u.email || "No Email",
  }));

  const snap = await db.collection("users").get();
  const firestoreUsers = snap.docs.map((doc) => ({
    uid: doc.id,
    name: doc.data().name || "No Name",
    email: doc.data().email || "No Email",
  }));

  const firestoreUids = new Set(firestoreUsers.map((u) => u.uid));
  const authUids = new Set(authUsers.map((u) => u.uid));

  const onlyInAuth = authUsers.filter((u) => !firestoreUids.has(u.uid));
  const onlyInFirestore = firestoreUsers.filter((u) => !authUids.has(u.uid));

  return { authUsers, firestoreUsers, onlyInAuth, onlyInFirestore };
});

// ─────────────────────────────────────────────────────────────────────────────
// 🔔 7. CALENDAR EVENT NOTIFICATION (callable)
//    Pastor taps "Notify Members" on any event card → this fires.
//    Expects: { title, description, dateMillis }
// ─────────────────────────────────────────────────────────────────────────────

exports.sendCalendarEventNotification = onCall(async (request) => {
  const { title, description, dateMillis } = request.data;

  if (!title) throw new Error("Missing event title");

  let dateStr = "";
  if (dateMillis) {
    const date = new Date(dateMillis);
    dateStr = date.toLocaleDateString("en-IN", {
      timeZone: "Asia/Kolkata",
      weekday: "short",
      day: "numeric",
      month: "short",
      hour: "2-digit",
      minute: "2-digit",
    });
  }

  const body = dateStr
    ? `${dateStr}${description ? " • " + description.substring(0, 60) : ""}`
    : description?.substring(0, 100) || "Check it out!";

  await sendToAllUsers({
    title: `📅 ${title}`,
    body,
    data: { route: "gvm_calendar" },
  });

  console.log(`Calendar event notification sent: ${title}`);
  return { success: true };
});