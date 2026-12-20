// 金爵國際 — 雲端提醒函式
// 每分鐘檢查「上班中」的人，滿 1 小時 50 分（快滿一節 2 小時前 10 分鐘）就發 Discord 通知。
// 不需要任何人開著 App，雲端自己跑。
const functions = require("firebase-functions");
const admin = require("firebase-admin");
const https = require("https");

admin.initializeApp();
const db = admin.firestore();

const DISCORD_WEBHOOK =
  "https://discord.com/api/webhooks/1579510323335929987/zKYm7yzB5SKWqfle33XvZuIwMmdfEos7lgtrK84ObodzRXchdZFmwcxSG1fHXwA6rp3c";

function postDiscord(content) {
  return new Promise((resolve) => {
    const data = JSON.stringify({ content });
    const u = new URL(DISCORD_WEBHOOK);
    const req = https.request(
      {
        hostname: u.hostname,
        path: u.pathname + u.search,
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Content-Length": Buffer.byteLength(data),
        },
      },
      (res) => {
        res.on("data", () => {});
        res.on("end", resolve);
      }
    );
    req.on("error", () => resolve());
    req.write(data);
    req.end();
  });
}

exports.shiftReminder = functions
  .region("asia-east1")
  .pubsub.schedule("every 1 minutes")
  .timeZone("Asia/Taipei")
  .onRun(async () => {
    const now = Date.now();

    // 還在上班中的（clockOut 是 null）
    const snap = await db
      .collection("attendances")
      .where("clockOut", "==", null)
      .get();
    if (snap.empty) return null;

    // 小姐名字 / 狀態對照表
    const hostSnap = await db.collection("hostesses").get();
    const names = {};
    const alive = {}; // 帳號是否還存在且未停用
    hostSnap.forEach((d) => {
      names[d.id] = d.data().name || "";
      alive[d.id] = d.data().active !== false; // 預設視為啟用
    });

    for (const doc of snap.docs) {
      const a = doc.data();
      if (!a.clockIn || typeof a.clockIn.toMillis !== "function") continue;
      const mins = Math.floor((now - a.clockIn.toMillis()) / 60000);

      // 已刪除/停用的帳號、或超過 14 小時忘了按下班的舊紀錄：
      // 直接幫它補上下班（＝上班時間），讓它永遠離開「上班中」清單，不再被掃到、也不再提醒。
      const isDeleted = !(a.hostessId in alive) || alive[a.hostessId] === false;
      if (isDeleted || mins > 840) {
        await doc.ref.update({ clockOut: a.clockIn });
        continue;
      }

      if (mins < 110) continue; // 還沒到 1 小時 50 分

      const dueBlock = Math.floor((mins - 110) / 120) + 1; // 第幾節快滿
      if (dueBlock <= (a.remindedBlock || 0)) continue; // 這節已提醒過

      const name = names[a.hostessId] || "小姐";
      const h = Math.floor(mins / 60);
      const m = mins % 60;
      const dur = h > 0 ? `${h} 小時 ${m} 分` : `${m} 分`;
      await postDiscord(
        `⏰ ${name} 時間要到了！已上班 ${dur}（第 ${dueBlock} 節快滿 2 小時，約剩 10 分鐘）`
      );
      await doc.ref.update({ remindedBlock: dueBlock });
    }
    return null;
  });
