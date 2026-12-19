import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:http/http.dart' as http;

// Firebase 專案設定（金爵國際 jinjue-bb2e4）
const firebaseOptions = FirebaseOptions(
  apiKey: 'AIzaSyARjwvtyV2QUE8S3NI4WwEr9bHL77-C_zI',
  authDomain: 'jinjue-bb2e4.firebaseapp.com',
  projectId: 'jinjue-bb2e4',
  storageBucket: 'jinjue-bb2e4.firebasestorage.app',
  messagingSenderId: '407139762657',
  appId: '1:407139762657:web:20914af0c4bc16495692a0',
  measurementId: 'G-KFZVCVQD9Y',
);

// ===================================================
// 金爵國際 出勤管理
// 小姐：上班打卡、外出、回店、下班打卡、看自己的紀錄
// 管理員：看今日人數、統計、管理名單
// 目前資料存在手機記憶體裡（重新整理會回到測試資料），
// 下一步接 Firebase 後，大家的手機就會同步。
// ===================================================

// 密碼加密（存進資料庫的是這個，不是原始密碼）
String hashPw(String pw) =>
    sha256.convert(utf8.encode('jinjue_v1_$pw')).toString();

// 管理員密碼的加密值（原始密碼不再出現在程式碼裡）
const adminAccount = 'e0938401211';
const adminPwHash =
    '45efa425127dc739679ea508f0da4c52d3786a700b355df64a017e6a4b08a659';

// 判斷資料庫裡存的是不是已加密（sha256 是 64 位十六進位）
bool looksHashed(String s) =>
    s.length == 64 && RegExp(r'^[0-9a-f]+$').hasMatch(s);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await loadLanguage(); // 讀取上次選的語言
  await Firebase.initializeApp(options: firebaseOptions);
  store.start(); // 連上雲端資料庫，開始即時同步
  runApp(MyApp());
}

// ===================================================
// 語言（中文 / 泰文）
// 畫面上的中文都用 tr('中文') 包起來，選泰文時會查下面的 thaiText 表
// ===================================================
String lang = 'zh'; // 'zh' = 中文，'th' = ไทย

Future<void> loadLanguage() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    lang = prefs.getString('lang') ?? 'zh';
  } catch (_) {}
}

// 切換語言：存起來，並讓所有畫面重畫
Future<void> setLanguage(String newLang) async {
  lang = newLang;
  final root = WidgetsBinding.instance.rootElement;
  if (root != null) {
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    root.visitChildren(mark);
  }
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('lang', newLang);
  } catch (_) {}
}

// 翻譯：tr('距離店家 {0} 公尺', [35]) → 中文或泰文
String tr(String zh, [List<Object?> args = const []]) {
  var text = lang == 'th' ? (thaiText[zh] ?? zh) : zh;
  for (var i = 0; i < args.length; i++) {
    text = text.replaceAll('{$i}', '${args[i]}');
  }
  return text;
}

// 右上角的語言切換按鈕
class LanguageButton extends StatelessWidget {
  final Color color;
  LanguageButton({super.key, this.color = Colors.white});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: '語言 / ภาษา',
      onSelected: setLanguage,
      itemBuilder: (_) => [
        CheckedPopupMenuItem(value: 'zh', checked: lang == 'zh', child: Text('中文')),
        CheckedPopupMenuItem(value: 'th', checked: lang == 'th', child: Text('ไทย')),
      ],
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.translate, color: color, size: 20),
            SizedBox(width: 4),
            Text(lang == 'th' ? 'ไทย' : '中文',
                style: TextStyle(color: color, fontSize: 14)),
          ],
        ),
      ),
    );
  }
}

const String appName = '金爵國際';
const Color gold = Color(0xFFC9A227);
const Color pageBg = Color(0xFFF5F5F5);

class MyApp extends StatelessWidget {
  MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: appName,
      theme: ThemeData(colorSchemeSeed: gold),
      home: StartupGate(),
    );
  }
}

// 等雲端資料載入好，再顯示登入頁（避免剛打開查無帳號）
class StartupGate extends StatelessWidget {
  StartupGate({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        if (store.connectError != null) {
          return Scaffold(
            backgroundColor: Colors.black,
            body: Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.cloud_off, size: 60, color: Colors.redAccent),
                    SizedBox(height: 16),
                    Text(tr('連不上雲端資料庫'),
                        style: TextStyle(color: Colors.white, fontSize: 18)),
                    SizedBox(height: 8),
                    Text(tr('請確認已在 Firebase 開啟 Firestore 資料庫（測試模式）'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white54)),
                  ],
                ),
              ),
            ),
          );
        }
        if (store.ready) return LoginPage();
        return Scaffold(
          backgroundColor: Colors.black,
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.diamond_outlined, size: 70, color: gold),
                SizedBox(height: 16),
                Text(appName,
                    style: TextStyle(
                        color: gold,
                        fontSize: 28,
                        fontWeight: FontWeight.bold)),
                SizedBox(height: 24),
                CircularProgressIndicator(color: gold),
                SizedBox(height: 16),
                Text(tr('連線中…'),
                    style: TextStyle(color: Colors.white54)),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ===================================================
// 小工具
// ===================================================
String two(int n) => n.toString().padLeft(2, '0');
String fmtTime(DateTime t) => '${two(t.hour)}:${two(t.minute)}';

// 把一段時間長度變成「X 小時 Y 分」
String fmtDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h <= 0) return tr('{0} 分', [m]);
  return tr('{0} 小時 {1} 分', [h, m]);
}

// 節數：每滿 2 小時＝1 節
int sessionCount(Duration d) => d.inMinutes ~/ 120;

// 工時換算成「N 節 + 尾數」顯示（2 小時 1 節，不滿 2 小時的尾數另外寫）
String fmtSessions(Duration d) {
  final jie = d.inMinutes ~/ 120;
  final rem = Duration(minutes: d.inMinutes % 120);
  if (jie <= 0) return fmtDuration(rem); // 不足一節，只寫時間
  if (rem.inMinutes == 0) return tr('{0} 節', [jie]); // 剛好整節
  return tr('{0} 節 {1}', [jie, fmtDuration(rem)]); // N 節 + 尾數
}

// 固定中文版（給 Discord 通知用，不跟著小姐的語言跑）
String fmtDurationZh(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  return h <= 0 ? '$m 分' : '$h 小時 $m 分';
}

// ===================================================
// 打卡時發通知到管理員的 Discord（webhook）
// 要換頻道就換下面這串網址
// ===================================================
const discordWebhook =
    'https://discord.com/api/webhooks/1579510323335929987/zKYm7yzB5SKWqfle33XvZuIwMmdfEos7lgtrK84ObodzRXchdZFmwcxSG1fHXwA6rp3c';

// 回傳空字串＝成功；否則回傳失敗原因（給測試按鈕顯示用）
Future<String> sendDiscordNotify(String message) async {
  if (discordWebhook.isEmpty) return '沒有設定 Discord 網址';
  try {
    final resp = await http.post(
      Uri.parse(discordWebhook),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'content': message}),
    );
    if (resp.statusCode >= 200 && resp.statusCode < 300) return '';
    return 'HTTP ${resp.statusCode}：${resp.body}';
  } catch (e) {
    return '連線失敗（可能被瀏覽器 CORS 擋住）：$e';
  }
}

// 快滿 2 小時（一節）前 10 分鐘提醒：在 1:50、3:50、5:50… 時各發一次 Discord 通知
// 由「小姐 App」和「管理員 App」開著時定期呼叫；用 remindedBlock 避免重複送
Future<void> maybeSendShiftReminders() async {
  final now = DateTime.now();
  for (final a in store.attendances) {
    if (a.clockOut != null) continue; // 只看還在上班的
    final mins = now.difference(a.clockIn).inMinutes;
    if (mins < 110) continue; // 還沒到 1 小時 50 分
    if (mins > 840) continue; // 超過 14 小時＝忘記按下班的舊紀錄，不提醒
    final dueBlock = ((mins - 110) ~/ 120) + 1; // 第幾節快滿
    if (dueBlock <= a.remindedBlock) continue; // 這節已經提醒過
    store.setRemindedBlock(a, dueBlock); // 先記下，避免重複
    final name = store.nameOf(a.hostessId);
    await sendDiscordNotify(
        '⏰ $name 時間要到了！已上班 ${fmtDurationZh(Duration(minutes: mins))}（第 $dueBlock 節快滿 2 小時，約剩 10 分鐘）');
  }
}

// 一次上班的工時（還沒下班就算到現在）
Duration shiftDuration(Attendance a) {
  final end = a.clockOut ?? DateTime.now();
  final diff = end.difference(a.clockIn);
  return diff.isNegative ? Duration.zero : diff;
}

// 多節工時合計（會處理「忘記下班」和重疊，避免同一段時間被重複計算）
// 規則：每一節最多算到下一節開始；還沒下班的，今天算到現在、過去的最多算到該營業日結束（隔天早上8點）
Duration totalWorked(List<Attendance> atts) {
  if (atts.isEmpty) return Duration.zero;
  final list = [...atts]..sort((a, b) => a.clockIn.compareTo(b.clockIn));
  final now = DateTime.now();
  var total = Duration.zero;
  for (var i = 0; i < list.length; i++) {
    final a = list[i];
    DateTime end;
    if (a.clockOut != null) {
      end = a.clockOut!;
    } else {
      // 忘記下班：今天的班算到現在，更早的最多算到該營業日結束
      final bdEnd =
          businessDay(a.clockIn).add(const Duration(days: 1, hours: 8));
      end = now.isBefore(bdEnd) ? now : bdEnd;
    }
    // 不能超過下一節的開始，避免重疊的時間被重複加總
    if (i + 1 < list.length && end.isAfter(list[i + 1].clockIn)) {
      end = list[i + 1].clockIn;
    }
    final d = end.difference(a.clockIn);
    if (d.inSeconds > 0) total += d;
  }
  return total;
}
const List<String> weekdays = ['一', '二', '三', '四', '五', '六', '日'];
const List<String> thaiWeekdays = ['จ.', 'อ.', 'พ.', 'พฤ.', 'ศ.', 'ส.', 'อา.'];
String fmtDate(DateTime d) => lang == 'th'
    ? '${d.day}/${d.month} (${thaiWeekdays[d.weekday - 1]})'
    : '${d.month}/${d.day}（${weekdays[d.weekday - 1]}）';
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

// 營業日：早上 8 點才換日，所以晚上上班、凌晨下班都算同一天
DateTime businessDay(DateTime t) =>
    dateOnly(t.subtract(Duration(hours: 8)));

bool inRange(DateTime day, DateTime start, DateTime end) =>
    !day.isBefore(start) && day.isBefore(end);

AppBar blackBar(String title, {List<Widget>? actions}) {
  return AppBar(
    backgroundColor: Colors.black,
    foregroundColor: Colors.white,
    centerTitle: true,
    title: Text(title),
    actions: [...?actions, LanguageButton()],
  );
}

void toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), duration: Duration(seconds: 2)),
    );
}

Future<bool> confirmDialog(
    BuildContext context, String title, String message) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: Text(tr('取消')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(c, true),
          child: Text(tr('確定')),
        ),
      ],
    ),
  );
  return result ?? false;
}

Widget logoutButton(BuildContext context) {
  return IconButton(
    icon: Icon(Icons.logout),
    tooltip: tr('登出'),
    onPressed: () async {
      final ok = await confirmDialog(context, tr('登出'), tr('確定要登出嗎？'));
      if (ok && context.mounted) {
        Navigator.pushAndRemoveUntil(
          context,
          MaterialPageRoute(builder: (_) => LoginPage()),
          (route) => false,
        );
      }
    },
  );
}

Widget bigButton(
    String label, IconData icon, Color color, VoidCallback onPressed) {
  return SizedBox(
    width: double.infinity,
    height: 56,
    child: ElevatedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon),
      label: Text(label, style: TextStyle(fontSize: 18)),
      style: ElevatedButton.styleFrom(
        backgroundColor: color,
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    ),
  );
}

// 白底數字小方塊（例如「今日上班 5 人」）
Widget statBox(String label, String value, {Color color = Colors.black}) {
  return Expanded(
    child: Container(
      padding: EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          Text(label, style: TextStyle(color: Colors.grey)),
          SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    ),
  );
}

Widget sectionTitle(String text) {
  return Padding(
    padding: EdgeInsets.only(top: 20, bottom: 8),
    child: Text(
      text,
      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
    ),
  );
}

// ===================================================
// 資料
// ===================================================
class Hostess {
  final String id;
  String name;
  String phone;
  String password;
  bool approved; // 自己註冊的帳號要管理員核准才能登入
  bool active; // 是否啟用中（停用＝封存，但紀錄保留）
  double? liveLat; // 即時定位（App 開著時每隔幾秒更新）
  double? liveLng;
  DateTime? liveAt; // 最後更新時間
  Hostess({
    required this.id,
    required this.name,
    required this.phone,
    required this.password,
    this.approved = true,
    this.active = true,
    this.liveLat,
    this.liveLng,
    this.liveAt,
  });
}

// 一個定位點
class LocationPoint {
  final double lat;
  final double lng;
  final double accuracy; // 誤差（公尺）
  LocationPoint({required this.lat, required this.lng, required this.accuracy});
}

// 一次上班（到了地點按上班開始 ～ 按下班結束）
class Attendance {
  final String docId; // Firestore 文件 id
  final String hostessId;
  final String place; // 工作地點
  final DateTime clockIn; // 上班（開始）時間
  DateTime? clockOut; // 下班（結束）時間
  LocationPoint? inLoc; // 上班打卡位置
  LocationPoint? outLoc; // 下班打卡位置
  String note; // 管理員備註
  double tai; // 轉台 台數（可小數，例如 1.5）
  int price; // 轉台 每台單價
  double taiChuan; // 傳播 台數
  int priceChuan; // 傳播 每台單價
  int adjust; // 微調金額（半台加成等，可正可負）
  bool settled; // 是否已結清
  int remindedBlock; // 已提醒到第幾節（避免重複通知）
  Attendance({
    this.docId = '',
    required this.hostessId,
    this.place = '',
    required this.clockIn,
    this.clockOut,
    this.inLoc,
    this.outLoc,
    this.note = '',
    this.tai = 0,
    this.price = 0,
    this.taiChuan = 0,
    this.priceChuan = 0,
    this.adjust = 0,
    this.settled = false,
    this.remindedBlock = 0,
  });
  double get taiTotal => tai + taiChuan; // 總台數
  int get amountZhuan => (tai * price).round(); // 轉台金額
  int get amountChuan => (taiChuan * priceChuan).round(); // 傳播金額
  int get amount => amountZhuan + amountChuan + adjust; // 小計
}

enum WorkStatus { notIn, working, off }

extension WorkStatusText on WorkStatus {
  String get label {
    switch (this) {
      case WorkStatus.notIn:
        return tr('未上班');
      case WorkStatus.working:
        return tr('工作中');
      case WorkStatus.off:
        return tr('已下班');
    }
  }

  Color get color {
    switch (this) {
      case WorkStatus.notIn:
        return Colors.grey;
      case WorkStatus.working:
        return Colors.green;
      case WorkStatus.off:
        return Colors.blueGrey;
    }
  }

  // 管理員列表排序：工作中 → 已下班 → 未上班
  int get sortRank {
    switch (this) {
      case WorkStatus.working:
        return 0;
      case WorkStatus.off:
        return 1;
      case WorkStatus.notIn:
        return 2;
    }
  }
}

class TimelineEvent {
  final DateTime time;
  final String label;
  final IconData icon;
  final Color color;
  final LocationPoint? loc;
  TimelineEvent(this.time, this.label, this.icon, this.color, this.loc);
}

// ===================================================
// 資料中心：所有資料和動作都在這裡
// 之後接 Firebase，主要就是改這一塊
// ===================================================
class AppStore extends ChangeNotifier {
  List<Hostess> hostesses = [];
  List<Attendance> attendances = [];
  List<String> commonPlaces = []; // 中文地點名
  Map<String, String> placeThai = {}; // 中文名 -> 泰文名

  // 依目前語言顯示地點名稱（泰文模式且有泰文名就顯示泰文）
  String placeLabel(String zh) {
    if (lang == 'th') {
      final th = placeThai[zh];
      if (th != null && th.isNotEmpty) return th;
    }
    return zh;
  }

  // ---------- 店家位置設定（管理員設定） ----------
  double? storeLat;
  double? storeLng;
  double radius = 100; // 允許範圍（公尺）
  bool requireInRange = true; // 上班打卡是否必須在範圍內
  int defaultPrice = 0; // 每台預設單價（第一個）
  int defaultPrice2 = 0; // 每台預設單價（第二個，可選）

  bool hostessesLoaded = false;
  bool settingsLoaded = false;
  String? connectError; // 連不上 Firestore 時的錯誤訊息
  bool get ready => hostessesLoaded && settingsLoaded;

  bool get hasStoreLocation => storeLat != null && storeLng != null;

  // Firestore 捷徑
  FirebaseFirestore get _db => FirebaseFirestore.instance;

  // 離店家幾公尺（沒設定店家位置就回傳 null）
  double? distanceToStore(LocationPoint p) {
    if (!hasStoreLocation) return null;
    return Geolocator.distanceBetween(storeLat!, storeLng!, p.lat, p.lng);
  }

  // ---------- 時間 / 位置 轉換 ----------
  static DateTime? _toDate(dynamic t) =>
      t == null ? null : (t as Timestamp).toDate();

  static Map<String, dynamic>? _locToMap(LocationPoint? l) => l == null
      ? null
      : {'lat': l.lat, 'lng': l.lng, 'acc': l.accuracy};

  static LocationPoint? _mapToLoc(dynamic m) => m == null
      ? null
      : LocationPoint(
          lat: (m['lat'] as num).toDouble(),
          lng: (m['lng'] as num).toDouble(),
          accuracy: (m['acc'] as num?)?.toDouble() ?? 0,
        );

  // ---------- 連上 Firestore，開始即時同步 ----------
  void start() {
    _db.collection('hostesses').snapshots().listen((snap) {
      hostesses = snap.docs.map((d) {
        final m = d.data();
        return Hostess(
          id: d.id,
          name: (m['name'] ?? '') as String,
          phone: (m['phone'] ?? '') as String,
          password: (m['password'] ?? '') as String,
          approved: (m['approved'] ?? true) as bool,
          active: (m['active'] ?? true) as bool,
          liveLat: (m['liveLat'] as num?)?.toDouble(),
          liveLng: (m['liveLng'] as num?)?.toDouble(),
          liveAt: _toDate(m['liveAt']),
        );
      }).toList();
      hostessesLoaded = true;
      notifyListeners();
    }, onError: _onError);

    _db.collection('attendances').snapshots().listen((snap) {
      attendances = snap.docs.map((d) {
        final m = d.data();
        return Attendance(
          docId: d.id,
          hostessId: (m['hostessId'] ?? '') as String,
          place: (m['place'] ?? '') as String,
          clockIn: _toDate(m['clockIn']) ?? DateTime.now(),
          clockOut: _toDate(m['clockOut']),
          inLoc: _mapToLoc(m['inLoc']),
          outLoc: _mapToLoc(m['outLoc']),
          note: (m['note'] ?? '') as String,
          tai: (m['tai'] as num?)?.toDouble() ?? 0,
          price: (m['price'] as num?)?.toInt() ?? 0,
          taiChuan: (m['taiChuan'] as num?)?.toDouble() ?? 0,
          priceChuan: (m['priceChuan'] as num?)?.toInt() ?? 0,
          adjust: (m['adjust'] as num?)?.toInt() ?? 0,
          settled: (m['settled'] ?? false) as bool,
          remindedBlock: (m['remindedBlock'] as num?)?.toInt() ?? 0,
        );
      }).toList();
      notifyListeners();
    });

    _db.doc('settings/store').snapshots().listen((doc) {
      if (doc.exists) {
        final m = doc.data()!;
        storeLat = (m['storeLat'] as num?)?.toDouble();
        storeLng = (m['storeLng'] as num?)?.toDouble();
        radius = (m['radius'] as num?)?.toDouble() ?? 100;
        requireInRange = (m['requireInRange'] ?? true) as bool;
        defaultPrice = (m['defaultPrice'] as num?)?.toInt() ?? 0;
        defaultPrice2 = (m['defaultPrice2'] as num?)?.toInt() ?? 0;
        commonPlaces = List<String>.from(m['places'] ?? const []);
        placeThai = Map<String, String>.from(m['placesThai'] ?? const {});
      } else {
        // 第一次使用：建立預設設定
        _db.doc('settings/store').set({
          'radius': 100,
          'requireInRange': true,
          'places': ['金星會館', '皇家飯店', '水晶酒店', '銀河KTV'],
        });
      }
      settingsLoaded = true;
      notifyListeners();
    }, onError: _onError);
  }

  // 連不上資料庫（通常是還沒開 Firestore 或規則擋住）
  void _onError(Object e) {
    connectError = '$e';
    hostessesLoaded = true;
    settingsLoaded = true;
    notifyListeners();
  }

  void setStoreSettings(
      double? lat, double? lng, double newRadius, bool require) {
    _db.doc('settings/store').set({
      'storeLat': lat,
      'storeLng': lng,
      'radius': newRadius,
      'requireInRange': require,
    }, SetOptions(merge: true));
  }

  // 每台預設單價（兩個）
  void setDefaultPrice(int price, int price2) {
    _db.doc('settings/store').set(
        {'defaultPrice': price, 'defaultPrice2': price2},
        SetOptions(merge: true));
  }

  Hostess? findByPhone(String phone) {
    for (final h in hostesses) {
      if (h.phone == phone) return h;
    }
    return null;
  }

  // 今天（營業日）最新的那一節（依上班時間取最晚，不受資料順序影響）
  Attendance? todayAttendance(String hostessId) {
    final today = businessDay(DateTime.now());
    Attendance? result;
    for (final a in attendances) {
      if (a.hostessId == hostessId && businessDay(a.clockIn) == today) {
        if (result == null || a.clockIn.isAfter(result.clockIn)) result = a;
      }
    }
    return result;
  }

  // 目前還在工作中的那一節（今天任何一節尚未下班的）
  Attendance? openAttendance(String hostessId) {
    final today = businessDay(DateTime.now());
    for (final a in attendances) {
      if (a.hostessId == hostessId &&
          businessDay(a.clockIn) == today &&
          a.clockOut == null) {
        return a;
      }
    }
    return null;
  }

  WorkStatus statusOf(String hostessId) {
    if (openAttendance(hostessId) != null) return WorkStatus.working;
    if (todayAttendance(hostessId) != null) return WorkStatus.off;
    return WorkStatus.notIn;
  }

  // 某人某天的所有上班紀錄（每一節）
  List<Attendance> attendancesOnDay(String hostessId, DateTime day) {
    return attendances
        .where((a) =>
            a.hostessId == hostessId && businessDay(a.clockIn) == day)
        .toList()
      ..sort((a, b) => a.clockIn.compareTo(b.clockIn));
  }

  List<TimelineEvent> eventsOnDay(String hostessId, DateTime day) {
    final events = <TimelineEvent>[];
    for (final a in attendancesOnDay(hostessId, day)) {
      events.add(TimelineEvent(
          a.clockIn,
          a.place.isEmpty ? tr('上班') : tr('上班：{0}', [placeLabel(a.place)]),
          Icons.login,
          Colors.green,
          a.inLoc));
      if (a.clockOut != null) {
        events.add(TimelineEvent(
            a.clockOut!, tr('下班'), Icons.logout, Colors.red, a.outLoc));
      }
    }
    events.sort((a, b) => a.time.compareTo(b.time));
    return events;
  }

  // 今天最後一次有定位的打卡（給地圖用）
  TimelineEvent? lastLocationToday(String hostessId) {
    final events = eventsOnDay(hostessId, businessDay(DateTime.now()))
        .where((e) => e.loc != null)
        .toList();
    return events.isEmpty ? null : events.last;
  }

  String nameOf(String hostessId) {
    for (final h in hostesses) {
      if (h.id == hostessId) return h.name;
    }
    return tr('（已刪除）');
  }

  // 用 id 取得最新的小姐資料（改名後，登入中的頁面才會跟著變）
  Hostess? hostessById(String hostessId) {
    for (final h in hostesses) {
      if (h.id == hostessId) return h;
    }
    return null;
  }

  // ---------- 打卡動作（都寫到 Firestore，畫面會透過即時同步自動更新）----------
  // 到了地點按上班：開始新的一節
  void clockIn(String hostessId, String place, {LocationPoint? loc}) {
    if (openAttendance(hostessId) != null) return; // 還在工作中就不重複開
    _db.collection('attendances').add({
      'hostessId': hostessId,
      'place': place,
      'clockIn': Timestamp.fromDate(DateTime.now()),
      'clockOut': null,
      'inLoc': _locToMap(loc),
      'outLoc': null,
    });
  }

  // 管理員手動補登一筆出勤（可指定上班／下班時間，並一併填台數）
  void addManualAttendance(
      String hostessId, DateTime clockIn, DateTime? clockOut,
      {double tai = 0,
      int price = 0,
      double taiChuan = 0,
      int priceChuan = 0,
      int adjust = 0}) {
    _db.collection('attendances').add({
      'hostessId': hostessId,
      'place': '',
      'clockIn': Timestamp.fromDate(clockIn),
      'clockOut': clockOut == null ? null : Timestamp.fromDate(clockOut),
      'inLoc': null,
      'outLoc': null,
      'tai': tai,
      'price': price,
      'taiChuan': taiChuan,
      'priceChuan': priceChuan,
      'adjust': adjust,
    });
  }

  // 按下班：結束目前這一節
  void clockOut(String hostessId, {LocationPoint? loc}) {
    final att = openAttendance(hostessId);
    if (att == null) return;
    _db.collection('attendances').doc(att.docId).update({
      'clockOut': Timestamp.fromDate(DateTime.now()),
      'outLoc': _locToMap(loc),
    });
  }

  // 管理員調整：設定某一節的下班時間
  void setClockOut(Attendance a, DateTime when) {
    _db.collection('attendances').doc(a.docId).update({
      'clockOut': Timestamp.fromDate(when),
    });
  }

  // 管理員調整：把某一節改回「還沒下班」
  void reopenSession(Attendance a) {
    _db
        .collection('attendances')
        .doc(a.docId)
        .update({'clockOut': null, 'outLoc': null});
  }

  // 管理員：刪除某一筆打卡紀錄
  void removeAttendance(Attendance a) {
    _db.collection('attendances').doc(a.docId).delete();
  }

  // 管理員：標記已結清／未結清
  void setSettled(Attendance a, bool settled) {
    _db.collection('attendances').doc(a.docId).update({'settled': settled});
  }

  // 記錄已提醒到第幾節（即時提醒用，避免重複）
  void setRemindedBlock(Attendance a, int block) {
    a.remindedBlock = block; // 先改本地，避免同一輪重複送
    _db
        .collection('attendances')
        .doc(a.docId)
        .update({'remindedBlock': block});
  }

  // 管理員：設定某一筆的備註
  void setNote(Attendance a, String note) {
    _db.collection('attendances').doc(a.docId).update({'note': note.trim()});
  }

  // 管理員：設定某一筆的台數、單價與微調金額（轉台＋傳播）
  void setTai(Attendance a, double tai, int price, double taiChuan,
      int priceChuan, int adjust) {
    _db.collection('attendances').doc(a.docId).update({
      'tai': tai,
      'price': price,
      'taiChuan': taiChuan,
      'priceChuan': priceChuan,
      'adjust': adjust,
    });
  }

  // ---------- 外出地點清單（管理員維護）----------
  bool addPlace(String name, String thai) {
    final n = name.trim();
    if (n.isEmpty || commonPlaces.contains(n)) return false;
    final thaiMap = {...placeThai};
    if (thai.trim().isNotEmpty) thaiMap[n] = thai.trim();
    _db.doc('settings/store').set(
        {'places': [...commonPlaces, n], 'placesThai': thaiMap},
        SetOptions(merge: true));
    return true;
  }

  bool renamePlace(int index, String newName, String thai) {
    final n = newName.trim();
    final old = commonPlaces[index];
    // 名稱不可與「其他」地點重複（跟自己同名可以，代表只改泰文）
    if (n.isEmpty ||
        (n != old && commonPlaces.contains(n))) {
      return false;
    }
    final list = [...commonPlaces];
    list[index] = n;
    final thaiMap = {...placeThai};
    thaiMap.remove(old); // 中文名改了，舊的泰文對應要搬過來
    if (thai.trim().isNotEmpty) {
      thaiMap[n] = thai.trim();
    } else {
      thaiMap.remove(n);
    }
    _db.doc('settings/store').set(
        {'places': list, 'placesThai': thaiMap}, SetOptions(merge: true));
    return true;
  }

  void removePlace(int index) {
    final old = commonPlaces[index];
    final list = [...commonPlaces]..removeAt(index);
    final thaiMap = {...placeThai}..remove(old);
    _db.doc('settings/store').set(
        {'places': list, 'placesThai': thaiMap}, SetOptions(merge: true));
  }

  // ---------- 名單管理 ----------
  // 已核准的人（今日、統計只算這些人）
  // 名單＝已核准且啟用中
  List<Hostess> get approvedHostesses =>
      hostesses.where((h) => h.approved && h.active).toList();

  // 已停用（封存）：紀錄保留，從日常名單隱藏
  List<Hostess> get archivedHostesses =>
      hostesses.where((h) => h.approved && !h.active).toList();

  // 等待核准的新註冊
  List<Hostess> get pendingHostesses =>
      hostesses.where((h) => !h.approved).toList();

  // 管理員新增：直接核准（密碼加密存）
  void addHostess(String name, String phone, String password) {
    _db.collection('hostesses').add({
      'name': name,
      'phone': phone,
      'password': hashPw(password),
      'approved': true,
    });
  }

  // 小姐自己註冊：等管理員核准（密碼加密存）
  void registerHostess(String name, String phone, String password) {
    _db.collection('hostesses').add({
      'name': name,
      'phone': phone,
      'password': hashPw(password),
      'approved': false,
    });
  }

  void approveHostess(Hostess h) {
    _db.collection('hostesses').doc(h.id).update({'approved': true});
  }

  // 即時定位：App 開著時小姐自己回報位置
  void updateLiveLocation(String hostessId, LocationPoint loc) {
    _db.collection('hostesses').doc(hostessId).update({
      'liveLat': loc.lat,
      'liveLng': loc.lng,
      'liveAt': Timestamp.fromDate(DateTime.now()),
    });
  }

  void updateHostess(Hostess h, String name, String phone, String password) {
    final data = <String, dynamic>{'name': name, 'phone': phone};
    if (password.isNotEmpty) data['password'] = hashPw(password); // 空白 = 不改密碼
    _db.collection('hostesses').doc(h.id).update(data);
  }

  // 舊帳號第一次用新版登入成功後，把明碼升級成加密
  void upgradePasswordHash(Hostess h, String plainPassword) {
    _db.collection('hostesses').doc(h.id).update({
      'password': hashPw(plainPassword),
    });
  }

  void removeHostess(Hostess h) {
    _db.collection('hostesses').doc(h.id).delete();
  }

  // 停用（封存）：從名單隱藏，但紀錄保留
  void archiveHostess(Hostess h) {
    _db.collection('hostesses').doc(h.id).update({'active': false});
  }

  // 復原：重新啟用
  void restoreHostess(Hostess h) {
    _db.collection('hostesses').doc(h.id).update({'active': true});
  }
}

final store = AppStore();

// ===================================================
// 定位
// ===================================================

// 取得目前位置（會顯示「定位中」），失敗回傳 null
Future<LocationPoint?> getCurrentLocation(BuildContext context) async {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      content: Row(
        children: [
          CircularProgressIndicator(),
          SizedBox(width: 20),
          Expanded(child: Text(tr('定位中，請稍候…'))),
        ],
      ),
    ),
  );

  LocationPoint? result;
  String? error;
  try {
    // 網頁版：直接取位置，瀏覽器會自己跳出詢問
    if (!kIsWeb) {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        error = tr('沒有定位權限，請到手機設定允許使用位置');
      }
    }
    if (error == null) {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.best,
          timeLimit: Duration(seconds: 20),
        ),
      );
      result = LocationPoint(
        lat: pos.latitude,
        lng: pos.longitude,
        accuracy: pos.accuracy,
      );
    }
  } catch (e) {
    error = tr('定位失敗：請確認手機定位已開啟，並允許 Safari 使用位置');
  }

  if (context.mounted) {
    Navigator.of(context, rootNavigator: true).pop(); // 關掉「定位中」
    if (error != null) toast(context, error);
  }
  return result;
}

// 安靜取得位置（不跳任何視窗），給「即時定位」背景更新用
Future<LocationPoint?> getLocationSilent() async {
  try {
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: LocationSettings(
        accuracy: LocationAccuracy.best,
        timeLimit: Duration(seconds: 15),
      ),
    );
    return LocationPoint(
        lat: pos.latitude, lng: pos.longitude, accuracy: pos.accuracy);
  } catch (_) {
    return null;
  }
}

// 在 Google 地圖打開位置
Future<void> openMap(double lat, double lng) async {
  final uri =
      Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lng');
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

// 位置的文字說明，例如「距離店家 35 公尺」
String locationText(LocationPoint? loc) {
  if (loc == null) return tr('沒有定位');
  final d = store.distanceToStore(loc);
  var text = d == null ? tr('已記錄位置') : tr('距離店家 {0} 公尺', [d.round()]);
  if (loc.accuracy > 100) text += tr('（訊號弱，誤差約 {0} 公尺）', [loc.accuracy.round()]);
  return text;
}

bool isOutOfRange(LocationPoint? loc) {
  if (loc == null) return false;
  final d = store.distanceToStore(loc);
  return d != null && d > store.radius;
}


// ===================================================
// 狀態小標籤
// ===================================================
class StatusChip extends StatelessWidget {
  final WorkStatus status;
  final bool large;
  StatusChip({super.key, required this.status, this.large = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: large
          ? EdgeInsets.symmetric(horizontal: 18, vertical: 6)
          : EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: status.color,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status.label,
        style: TextStyle(
          color: Colors.white,
          fontSize: large ? 18 : 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }
}

// ===================================================
// 登入頁
// ===================================================
class LoginPage extends StatefulWidget {
  LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  bool isAdmin = false;
  bool hidePassword = true;
  bool remember = false;
  final accountController = TextEditingController();
  final passwordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadRemembered();
  }

  // 讀取上次記住的帳密，自動帶入
  Future<void> _loadRemembered() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!(prefs.getBool('rememberLogin') ?? false)) return;
      if (!mounted) return;
      setState(() {
        remember = true;
        isAdmin = prefs.getBool('savedIsAdmin') ?? false;
        accountController.text = prefs.getString('savedAccount') ?? '';
        passwordController.text = prefs.getString('savedPassword') ?? '';
      });
    } catch (_) {}
  }

  // 依「記住」勾選狀態，存起來或清掉
  Future<void> _saveRemembered(String account, String password) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (remember) {
        await prefs.setBool('rememberLogin', true);
        await prefs.setBool('savedIsAdmin', isAdmin);
        await prefs.setString('savedAccount', account);
        await prefs.setString('savedPassword', password);
      } else {
        await prefs.remove('rememberLogin');
        await prefs.remove('savedIsAdmin');
        await prefs.remove('savedAccount');
        await prefs.remove('savedPassword');
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    accountController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  void login() {
    final account = accountController.text.trim();
    final password = passwordController.text;

    if (account.isEmpty || password.isEmpty) {
      toast(context, tr('請輸入帳號和密碼'));
      return;
    }
    if (password.length < 6) {
      toast(context, tr('密碼至少 6 碼'));
      return;
    }

    if (isAdmin) {
      if (account != adminAccount || hashPw(password) != adminPwHash) {
        toast(context, tr('管理員帳號或密碼錯誤'));
        return;
      }
      _saveRemembered(account, password);
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => AdminHome()),
      );
    } else {
      final h = store.findByPhone(account);
      if (h == null) {
        toast(context, tr('查無此手機號碼，請先註冊'));
        return;
      }
      // 密碼比對：新帳號存的是加密值；舊帳號還是明碼，比對成功後自動升級
      bool passwordOk;
      if (looksHashed(h.password)) {
        passwordOk = h.password == hashPw(password);
      } else {
        passwordOk = h.password == password;
        if (passwordOk) store.upgradePasswordHash(h, password);
      }
      if (!passwordOk) {
        toast(context, tr('密碼錯誤'));
        return;
      }
      if (!h.approved) {
        toast(context, tr('帳號審核中，請等管理員核准'));
        return;
      }
      if (!h.active) {
        toast(context, tr('此帳號已停用，請聯絡管理員'));
        return;
      }
      _saveRemembered(account, password);
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => HostessHome(hostess: h)),
      );
    }
  }

  Widget roleButton(String label, bool admin) {
    final selected = isAdmin == admin;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() {
          isAdmin = admin;
          accountController.clear();
        }),
        child: Container(
          padding: EdgeInsets.symmetric(vertical: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? gold : Colors.transparent,
            border: Border.all(color: gold),
            borderRadius: BorderRadius.circular(30),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.black : gold,
              fontWeight: FontWeight.bold,
              fontSize: 16,
            ),
          ),
        ),
      ),
    );
  }

  Widget inputBox({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    bool obscure = false,
    TextInputType keyboardType = TextInputType.text,
    Widget? suffix,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: Icon(icon),
        suffixIcon: suffix,
        filled: true,
        fillColor: Colors.white,
        contentPadding: EdgeInsets.symmetric(vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(30),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned(
              top: 4,
              right: 4,
              child: LanguageButton(color: gold),
            ),
            Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: 36),
            child: Column(
              children: [
                Icon(Icons.diamond_outlined, size: 80, color: gold),
                SizedBox(height: 8),
                Text(
                  appName,
                  style: TextStyle(
                    color: gold,
                    fontSize: 36,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  tr('出勤管理系統'),
                  style: TextStyle(color: Colors.white70, fontSize: 16),
                ),
                SizedBox(height: 36),
                Row(
                  children: [
                    roleButton(tr('小姐登入'), false),
                    SizedBox(width: 12),
                    roleButton(tr('管理員'), true),
                  ],
                ),
                SizedBox(height: 20),
                inputBox(
                  controller: accountController,
                  hint: isAdmin ? tr('管理員帳號') : tr('手機號碼'),
                  icon: isAdmin ? Icons.person : Icons.phone_iphone,
                  keyboardType:
                      isAdmin ? TextInputType.text : TextInputType.phone,
                ),
                SizedBox(height: 12),
                inputBox(
                  controller: passwordController,
                  hint: tr('密碼'),
                  icon: Icons.lock,
                  obscure: hidePassword,
                  suffix: IconButton(
                    icon: Icon(
                      hidePassword ? Icons.visibility_off : Icons.visibility,
                    ),
                    onPressed: () =>
                        setState(() => hidePassword = !hidePassword),
                  ),
                ),
                SizedBox(height: 4),
                Row(
                  children: [
                    Checkbox(
                      value: remember,
                      onChanged: (v) =>
                          setState(() => remember = v ?? false),
                      activeColor: gold,
                      checkColor: Colors.black,
                      side: BorderSide(color: Colors.white54),
                    ),
                    Text(tr('記住帳號密碼'),
                        style: TextStyle(color: Colors.white)),
                  ],
                ),
                SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton(
                    onPressed: login,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: gold,
                      foregroundColor: Colors.black,
                      shape: StadiumBorder(),
                    ),
                    child: Text(
                      tr('登入'),
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                if (!isAdmin)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(tr('還沒有帳號？'),
                          style: TextStyle(color: Colors.white)),
                      TextButton(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => RegisterPage()),
                        ),
                        child: Text(
                          tr('註冊'),
                          style: TextStyle(
                            color: gold,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
          ],
        ),
      ),
    );
  }
}

// ===================================================
// 小姐端
// ===================================================
class HostessHome extends StatefulWidget {
  final Hostess hostess;
  HostessHome({super.key, required this.hostess});

  @override
  State<HostessHome> createState() => _HostessHomeState();
}

class _HostessHomeState extends State<HostessHome> {
  int tab = 0;
  Timer? _liveTimer;

  @override
  void initState() {
    super.initState();
    _reportLocation(); // 一進來先回報一次
    // 即時定位：App 開著、上班中時，每 20 秒回報一次位置
    _liveTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      _reportLocation();
      maybeSendShiftReminders(); // 快滿一節時提醒
    });
  }

  Future<void> _reportLocation() async {
    // 只有「上班中」才回報，省電也保護隱私
    if (store.openAttendance(widget.hostess.id) == null) return;
    final loc = await getLocationSilent();
    if (loc != null) store.updateLiveLocation(widget.hostess.id, loc);
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pageBg,
      appBar: blackBar(appName, actions: [logoutButton(context)]),
      // store 資料一變，這裡就自動重畫
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          // 每次都抓雲端最新的資料（管理員改名後，這邊也會跟著變、通知也用新名字）
          final current = store.hostessById(widget.hostess.id) ?? widget.hostess;
          return tab == 0
              ? ClockPanel(hostess: current)
              : RecordsView(hostess: current);
        },
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: tab,
        selectedItemColor: Colors.black,
        onTap: (i) => setState(() => tab = i),
        items: [
          BottomNavigationBarItem(icon: Icon(Icons.touch_app), label: tr('打卡')),
          BottomNavigationBarItem(icon: Icon(Icons.history), label: tr('我的紀錄')),
        ],
      ),
    );
  }
}

// 打卡畫面
class ClockPanel extends StatelessWidget {
  final Hostess hostess;
  ClockPanel({super.key, required this.hostess});

  // 取得打卡位置（直接定位，不再跳說明視窗）
  Future<LocationPoint?> locate(BuildContext context) async {
    return getCurrentLocation(context);
  }

  String savedText(LocationPoint? loc) => loc == null ? '' : tr('（已記錄位置）');

  // 上班：直接定位後自動開始（不用選地點）
  Future<void> doClockIn(BuildContext context) async {
    final loc = await locate(context);
    if (!context.mounted) return;
    store.clockIn(hostess.id, '', loc: loc);
    final now = DateTime.now();
    toast(context, tr('上班成功 {0}{1}', [fmtTime(now), savedText(loc)]));
    // 通知管理員（Discord）—— 固定中文，給管理員看
    var extra = '';
    if (loc != null && store.hasStoreLocation) {
      final d = store.distanceToStore(loc);
      if (d != null) extra = '　距離店家 ${d.round()} 公尺';
    }
    final err = await sendDiscordNotify('🟢 ${hostess.name} 上班　${fmtTime(now)}$extra');
    if (err.isNotEmpty && context.mounted) toast(context, 'Discord 通知失敗：$err');
  }

  Future<void> doClockOut(BuildContext context) async {
    final ok = await confirmDialog(context, tr('下班'), tr('確定要下班結束了嗎？'));
    if (!ok || !context.mounted) return;
    final open = store.openAttendance(hostess.id); // 先抓本節，算工時
    final loc = await locate(context);
    if (!context.mounted) return;
    store.clockOut(hostess.id, loc: loc);
    final now = DateTime.now();
    toast(context, tr('下班成功，辛苦了！{0}', [savedText(loc)]));
    final dur = open != null ? now.difference(open.clockIn) : Duration.zero;
    final err = await sendDiscordNotify(
        '🔴 ${hostess.name} 下班　${fmtTime(now)}　工時 ${fmtDurationZh(dur)}');
    if (err.isNotEmpty && context.mounted) toast(context, 'Discord 通知失敗：$err');
  }

  List<Widget> actionButtons(BuildContext context, WorkStatus status) {
    switch (status) {
      case WorkStatus.notIn:
        return [
          bigButton(tr('上班（選地點開始）'), Icons.login, Colors.green,
              () => doClockIn(context)),
        ];
      case WorkStatus.working:
        return [
          bigButton(tr('下班（結束）'), Icons.logout, Colors.red,
              () => doClockOut(context)),
        ];
      case WorkStatus.off:
        return [
          Text(tr('目前已下班，辛苦了！'), style: TextStyle(fontSize: 16)),
          SizedBox(height: 16),
          bigButton(tr('再上班（新的一節）'), Icons.login, Colors.green,
              () => doClockIn(context)),
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = store.statusOf(hostess.id);
    final open = store.openAttendance(hostess.id);
    final now = DateTime.now();

    return ListView(
      padding: EdgeInsets.all(16),
      children: [
        Card(
          color: Colors.white,
          child: Padding(
            padding: EdgeInsets.all(20),
            child: Column(
              children: [
                Text(
                  tr('{0}，你好', [hostess.name]),
                  style: TextStyle(
                      fontSize: 22, fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 4),
                Text(tr('今天 {0}', [fmtDate(now)]),
                    style: TextStyle(color: Colors.grey)),
                SizedBox(height: 16),
                StatusChip(status: status, large: true),
                if (open != null) ...[
                  SizedBox(height: 8),
                  Text(
                    tr('上班 {0}・已上班 {1}', [
                      fmtTime(open.clockIn),
                      fmtDuration(shiftDuration(open))
                    ]),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15),
                  ),
                ],
                SizedBox(height: 20),
                ...actionButtons(context, status),
              ],
            ),
          ),
        ),
        sectionTitle(tr('今日紀錄')),
        TodayTimeline(hostessId: hostess.id),
      ],
    );
  }
}

// 選外出地點的視窗（只能從管理員設定的清單點選）
class PlaceDialog extends StatefulWidget {
  PlaceDialog({super.key});

  @override
  State<PlaceDialog> createState() => _PlaceDialogState();
}

class _PlaceDialogState extends State<PlaceDialog> {
  String? selected;

  @override
  Widget build(BuildContext context) {
    final places = store.commonPlaces;

    return AlertDialog(
      title: Text(tr('要去哪裡？')),
      content: SingleChildScrollView(
        child: places.isEmpty
            ? Text(tr('還沒有外出地點，請管理員先設定'),
                style: TextStyle(color: Colors.grey))
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: places.map((p) {
                  return RadioListTile<String>(
                    title: Text(store.placeLabel(p)),
                    value: p,
                    groupValue: selected,
                    contentPadding: EdgeInsets.zero,
                    onChanged: (v) => setState(() => selected = v),
                  );
                }).toList(),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('取消')),
        ),
        if (places.isNotEmpty)
          TextButton(
            onPressed: () {
              if (selected == null) {
                toast(context, tr('請選擇外出地點'));
                return;
              }
              Navigator.pop(context, selected);
            },
            child: Text(tr('出發')),
          ),
      ],
    );
  }
}

// 今日時間軸
class TodayTimeline extends StatelessWidget {
  final String hostessId;
  TodayTimeline({super.key, required this.hostessId});

  @override
  Widget build(BuildContext context) {
    final events = store.eventsOnDay(hostessId, businessDay(DateTime.now()));
    if (events.isEmpty) {
      return Card(
        color: Colors.white,
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text(tr('今天還沒有紀錄'), style: TextStyle(color: Colors.grey)),
        ),
      );
    }
    return Card(
      color: Colors.white,
      child: Column(
        children: events.map((e) {
          final loc = e.loc;
          return ListTile(
            dense: true,
            leading: Icon(e.icon, color: e.color),
            title: Text(e.label, style: TextStyle(fontSize: 15)),
            subtitle: Text(
              loc == null ? tr('沒有定位') : tr('📍 {0}（點我看地圖）', [locationText(loc)]),
              style: TextStyle(
                color: isOutOfRange(loc) && e.label == tr('上班打卡')
                    ? Colors.red
                    : Colors.grey,
              ),
            ),
            trailing: Text(fmtTime(e.time),
                style: TextStyle(fontSize: 15)),
            onTap: loc == null ? null : () => openMap(loc.lat, loc.lng),
          );
        }).toList(),
      ),
    );
  }
}

// 個人紀錄（小姐看自己的、管理員點進去看某個人的，都用這個）
class RecordsView extends StatelessWidget {
  final Hostess hostess;
  final List<Widget> header; // 放在最上面的額外內容（管理員頁用）
  final bool canEdit; // 管理員進來時＝true，每筆紀錄可以調整下班
  RecordsView(
      {super.key,
      required this.hostess,
      this.header = const [],
      this.canEdit = false});

  @override
  Widget build(BuildContext context) {
    final today = businessDay(DateTime.now());
    final monthStart = DateTime(today.year, today.month, 1);
    final monthEnd = DateTime(today.year, today.month + 1, 1);

    final atts = store.attendances
        .where((a) =>
            a.hostessId == hostess.id &&
            inRange(businessDay(a.clockIn), monthStart, monthEnd))
        .toList()
      ..sort((a, b) => b.clockIn.compareTo(a.clockIn));

    // 本月總工時（逐營業日用 totalWorked，和管理員「統計」頁同一套算法）
    final byDay = <DateTime, List<Attendance>>{};
    for (final a in atts) {
      byDay.putIfAbsent(businessDay(a.clockIn), () => []).add(a);
    }
    var monthTotal = Duration.zero;
    for (final dayAtts in byDay.values) {
      monthTotal += totalWorked(dayAtts);
    }
    // 本月台數與業績金額（分轉台／傳播）
    var monthTaiZ = 0.0, monthTaiC = 0.0;
    var monthMoney = 0;
    var monthUnsettled = 0; // 未結清金額
    for (final a in atts) {
      monthTaiZ += a.tai;
      monthTaiC += a.taiChuan;
      monthMoney += a.amount;
      if (!a.settled) monthUnsettled += a.amount;
    }
    final monthTai = monthTaiZ + monthTaiC;

    return ListView(
      padding: EdgeInsets.all(16),
      children: [
        ...header,
        Text(tr('{0} 月統計', [today.month]),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        SizedBox(height: 8),
        Row(
          children: [
            statBox(
                tr('出勤'),
                tr('{0} 天', [
                  atts.map((a) => businessDay(a.clockIn)).toSet().length
                ])),
            SizedBox(width: 8),
            statBox(tr('場次'), tr('{0} 節', [sessionCount(monthTotal)]),
                color: Colors.orange),
            SizedBox(width: 8),
            statBox(tr('總工時'), fmtDuration(monthTotal), color: gold),
          ],
        ),
        // 台數／業績只有管理員看得到，小姐看不到
        if (canEdit) ...[
          SizedBox(height: 8),
          Row(
            children: [
              statBox(tr('轉台'), tr('{0} 台', [fmtTai(monthTaiZ)]),
                  color: Colors.teal),
              SizedBox(width: 8),
              statBox(tr('傳播'), tr('{0} 台', [fmtTai(monthTaiC)]),
                  color: Colors.deepPurple),
              SizedBox(width: 8),
              statBox(tr('總台數'), tr('{0} 台', [fmtTai(monthTai)]),
                  color: Colors.blueGrey),
            ],
          ),
          SizedBox(height: 8),
          Row(
            children: [
              statBox(tr('業績'), fmtMoney(monthMoney), color: Colors.green),
              SizedBox(width: 8),
              statBox(tr('未結清'), fmtMoney(monthUnsettled),
                  color: monthUnsettled > 0 ? Colors.red : Colors.green),
            ],
          ),
        ],
        sectionTitle(tr('出勤明細')),
        if (atts.isEmpty)
          Text(tr('這個月還沒有出勤紀錄'), style: TextStyle(color: Colors.grey)),
        ...atts.map((a) {
          final day = businessDay(a.clockIn);
          final working = a.clockOut == null;
          final timeText = working
              ? tr('{0} 上班中・已上班 {1}',
                  [fmtTime(a.clockIn), fmtDuration(shiftDuration(a))])
              : tr('{0} ～ {1}・工時 {2}', [
                  fmtTime(a.clockIn),
                  fmtTime(a.clockOut!),
                  fmtDuration(shiftDuration(a))
                ]);
          return Card(
            color: (canEdit && a.settled) ? Color(0xFFE9F7EC) : Colors.white,
            margin: EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: EdgeInsets.fromLTRB(14, 12, 14, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 上半：圖示 + 日期時間（文字用整個寬度，不會被按鈕擠）
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                          a.inLoc != null
                              ? Icons.location_on
                              : Icons.schedule,
                          color: Colors.orange),
                      SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                a.place.isEmpty
                                    ? fmtDate(day)
                                    : '${fmtDate(day)}　${store.placeLabel(a.place)}',
                                style:
                                    TextStyle(fontWeight: FontWeight.bold)),
                            SizedBox(height: 2),
                            Text(timeText,
                                style: TextStyle(color: Colors.grey.shade700)),
                            if (canEdit && a.amount != 0) ...[
                              if (a.tai > 0)
                                Padding(
                                  padding: EdgeInsets.only(top: 2),
                                  child: Text(
                                      '🎲 轉台 ${fmtTai(a.tai)} 台 × ${fmtMoney(a.price)} = ${fmtMoney(a.amountZhuan)}',
                                      style: TextStyle(
                                          color: Colors.teal.shade700,
                                          fontWeight: FontWeight.w600)),
                                ),
                              if (a.taiChuan > 0)
                                Padding(
                                  padding: EdgeInsets.only(top: 2),
                                  child: Text(
                                      '📣 傳播 ${fmtTai(a.taiChuan)} 台 × ${fmtMoney(a.priceChuan)} = ${fmtMoney(a.amountChuan)}',
                                      style: TextStyle(
                                          color: Colors.deepPurple.shade400,
                                          fontWeight: FontWeight.w600)),
                                ),
                              Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Text(
                                    '＝ 合計 ${fmtMoney(a.amount)}${a.adjust != 0 ? (a.adjust > 0 ? '（含微調 ＋${fmtMoney(a.adjust)}）' : '（含微調 −${fmtMoney(-a.adjust)}）') : ''}',
                                    style: TextStyle(
                                        color: Colors.green.shade700,
                                        fontWeight: FontWeight.bold)),
                              ),
                            ],
                            if (canEdit && a.note.isNotEmpty)
                              Padding(
                                padding: EdgeInsets.only(top: 2),
                                child: Text('📝 ${a.note}',
                                    style: TextStyle(
                                        color: Colors.blue.shade700,
                                        fontWeight: FontWeight.w500)),
                              ),
                            // 結清狀態（管理員看得到）
                            if (canEdit)
                              Padding(
                                padding: EdgeInsets.only(top: 4),
                                child: Container(
                                  padding: EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: a.settled
                                        ? Colors.green
                                        : Colors.orange.shade700,
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                      a.settled ? tr('✓ 已結清') : tr('● 未結清'),
                                      style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold)),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  // 下半：管理員操作按鈕（會自動換行，手機也不會擠）
                  if (canEdit)
                    Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          OutlinedButton.icon(
                            icon: Icon(Icons.schedule, size: 16),
                            label: Text(working ? tr('幫下班') : tr('改下班')),
                            onPressed: () => editSessionDialog(context, a),
                          ),
                          OutlinedButton.icon(
                            icon: Icon(Icons.confirmation_number,
                                size: 16, color: Colors.green),
                            label: Text(
                                a.taiTotal > 0
                                    ? '${fmtTai(a.taiTotal)} 台'
                                    : tr('台數'),
                                style: TextStyle(color: Colors.green)),
                            style: OutlinedButton.styleFrom(
                                side: BorderSide(color: Colors.green)),
                            onPressed: () => editTaiDialog(context, a),
                          ),
                          OutlinedButton.icon(
                            icon: Icon(Icons.edit_note,
                                size: 16, color: Colors.blue),
                            label: Text(tr('備註'),
                                style: TextStyle(color: Colors.blue)),
                            style: OutlinedButton.styleFrom(
                                side: BorderSide(color: Colors.blue)),
                            onPressed: () => editNoteDialog(context, a),
                          ),
                          // 結清切換
                          OutlinedButton.icon(
                            icon: Icon(
                                a.settled
                                    ? Icons.undo
                                    : Icons.check_circle,
                                size: 16,
                                color: a.settled
                                    ? Colors.orange.shade800
                                    : Colors.green),
                            label: Text(
                                a.settled ? tr('改未結清') : tr('標記結清'),
                                style: TextStyle(
                                    color: a.settled
                                        ? Colors.orange.shade800
                                        : Colors.green)),
                            style: OutlinedButton.styleFrom(
                                side: BorderSide(
                                    color: a.settled
                                        ? Colors.orange.shade800
                                        : Colors.green)),
                            onPressed: () =>
                                store.setSettled(a, !a.settled),
                          ),
                          OutlinedButton.icon(
                            icon: Icon(Icons.delete,
                                size: 16, color: Colors.red),
                            label: Text(tr('刪除'),
                                style: TextStyle(color: Colors.red)),
                            style: OutlinedButton.styleFrom(
                                side: BorderSide(color: Colors.red)),
                            onPressed: () async {
                              final ok = await confirmDialog(
                                  context,
                                  tr('刪除這筆'),
                                  tr('確定刪除這筆打卡？\n{0}\n（刪除後無法復原）',
                                      ['${fmtDate(day)}　$timeText']));
                              if (ok) store.removeAttendance(a);
                            },
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

// ===================================================
// 管理員端
// ===================================================
class AdminHome extends StatefulWidget {
  AdminHome({super.key});

  @override
  State<AdminHome> createState() => _AdminHomeState();
}

class _AdminHomeState extends State<AdminHome> {
  int tab = 0;
  Timer? _reminderTimer;

  @override
  void initState() {
    super.initState();
    // 管理員 App 開著時，每 30 秒檢查有沒有人快滿一節，要提醒
    maybeSendShiftReminders();
    _reminderTimer = Timer.periodic(
        const Duration(seconds: 30), (_) => maybeSendShiftReminders());
  }

  @override
  void dispose() {
    _reminderTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 整個畫面都跟著 store 更新（名單上的待審核數字才會即時變）
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final pending = store.pendingHostesses.length;
        Widget body;
        if (tab == 0) {
          body = AdminTodayView();
        } else if (tab == 1) {
          body = MapView();
        } else if (tab == 2) {
          body = AdminStatsView();
        } else {
          body = RosterView();
        }
        return Scaffold(
          backgroundColor: pageBg,
          appBar: blackBar(tr('{0} 管理', [appName]), actions: [
            IconButton(
              icon: Icon(Icons.settings),
              tooltip: tr('設定'),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => StoreSettingsPage()),
              ),
            ),
            logoutButton(context),
          ]),
          body: body,
          floatingActionButton: tab == 3
              ? FloatingActionButton(
                  backgroundColor: gold,
                  foregroundColor: Colors.black,
                  onPressed: () => editHostessDialog(context, null),
                  child: Icon(Icons.person_add),
                )
              : null,
          bottomNavigationBar: BottomNavigationBar(
            currentIndex: tab,
            selectedItemColor: Colors.black,
            type: BottomNavigationBarType.fixed,
            onTap: (i) => setState(() => tab = i),
            items: [
              BottomNavigationBarItem(
                  icon: Icon(Icons.today), label: tr('今日')),
              BottomNavigationBarItem(
                  icon: Icon(Icons.map), label: tr('地圖')),
              BottomNavigationBarItem(
                  icon: Icon(Icons.bar_chart), label: tr('統計')),
              BottomNavigationBarItem(
                icon: Badge(
                  isLabelVisible: pending > 0,
                  label: Text('$pending'),
                  child: Icon(Icons.people),
                ),
                label: tr('名單'),
              ),
            ],
          ),
        );
      },
    );
  }
}

// 今日總覽
class AdminTodayView extends StatefulWidget {
  AdminTodayView({super.key});
  @override
  State<AdminTodayView> createState() => _AdminTodayViewState();
}

class _AdminTodayViewState extends State<AdminTodayView> {
  DateTime sel = businessDay(DateTime.now()); // 目前看哪一天

  @override
  Widget build(BuildContext context) {
    final today = businessDay(DateTime.now());
    final isToday = sel == today;

    // 選定那天的統計
    var cameCount = 0, totalSessions = 0, totalMoney = 0;
    var totalTai = 0.0;
    var totalDur = Duration.zero;
    for (final h in store.approvedHostesses) {
      final atts = store.attendancesOnDay(h.id, sel);
      if (atts.isEmpty) continue;
      cameCount++;
      final dur = totalWorked(atts);
      totalDur += dur;
      totalSessions += sessionCount(dur);
      for (final a in atts) {
        totalTai += a.taiTotal;
        totalMoney += a.amount;
      }
    }

    // 今天用即時狀態排序；其他天把有上班的排前面
    final statuses = {
      for (final h in store.approvedHostesses) h.id: store.statusOf(h.id),
    };
    final sorted = [...store.approvedHostesses];
    if (isToday) {
      sorted.sort((a, b) =>
          statuses[a.id]!.sortRank.compareTo(statuses[b.id]!.sortRank));
    } else {
      sorted.sort((a, b) {
        final aw = store.attendancesOnDay(a.id, sel).isNotEmpty ? 0 : 1;
        final bw = store.attendancesOnDay(b.id, sel).isNotEmpty ? 0 : 1;
        return aw.compareTo(bw);
      });
    }
    int liveCount(WorkStatus s) =>
        statuses.values.where((x) => x == s).length;

    return ListView(
      padding: EdgeInsets.all(16),
      children: [
        // 日期切換列：← 日期 →（不能看到未來）
        Row(
          children: [
            IconButton(
              icon: Icon(Icons.chevron_left),
              tooltip: tr('前一天'),
              onPressed: () => setState(
                  () => sel = sel.subtract(const Duration(days: 1))),
            ),
            Expanded(
              child: Text(
                isToday
                    ? tr('今日 {0}', [fmtDate(sel)])
                    : fmtDate(sel),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            IconButton(
              icon: Icon(Icons.chevron_right),
              tooltip: tr('後一天'),
              onPressed: isToday
                  ? null
                  : () => setState(
                      () => sel = sel.add(const Duration(days: 1))),
            ),
          ],
        ),
        if (!isToday)
          Center(
            child: TextButton.icon(
              icon: Icon(Icons.today, size: 18),
              label: Text(tr('回今天')),
              onPressed: () => setState(() => sel = today),
            ),
          ),
        SizedBox(height: 8),
        Row(
          children: [
            statBox(tr('上班人數'), tr('{0} 人', [cameCount]), color: gold),
            SizedBox(width: 8),
            statBox(tr('總節數'), tr('{0} 節', [totalSessions]),
                color: Colors.orange),
            SizedBox(width: 8),
            statBox(tr('總工時'), fmtDuration(totalDur), color: Colors.brown),
          ],
        ),
        SizedBox(height: 8),
        Row(
          children: [
            statBox(tr('台數'), tr('{0} 台', [fmtTai(totalTai)]),
                color: Colors.teal),
            SizedBox(width: 8),
            statBox(tr('業績'), fmtMoney(totalMoney), color: Colors.green),
          ],
        ),
        // 今天才顯示即時「工作中／未上班」
        if (isToday) ...[
          SizedBox(height: 8),
          Row(
            children: [
              statBox(tr('工作中'),
                  tr('{0} 人', [liveCount(WorkStatus.working)]),
                  color: Colors.green),
              SizedBox(width: 8),
              statBox(tr('未上班'),
                  tr('{0} 人', [liveCount(WorkStatus.notIn)]),
                  color: Colors.grey),
            ],
          ),
        ],
        sectionTitle(isToday ? tr('每個人目前狀態') : tr('當天每個人')),
        ...sorted.map((h) {
          final atts = store.attendancesOnDay(h.id, sel);
          final total = totalWorked(atts);
          final worked = atts.isNotEmpty;
          final status = statuses[h.id]!;
          final open = store.openAttendance(h.id);

          String detail;
          if (isToday) {
            switch (status) {
              case WorkStatus.notIn:
                detail = tr('尚未上班');
                break;
              case WorkStatus.working:
                final warn =
                    isOutOfRange(open!.inLoc) ? tr('\n⚠ 上班不在店家範圍') : '';
                detail = tr('工作中・上班 {0}・已上班 {1}・今日 {2}{3}', [
                  fmtTime(open.clockIn),
                  fmtDuration(shiftDuration(open)),
                  fmtSessions(total),
                  warn,
                ]);
                break;
              case WorkStatus.off:
                detail = tr('今日 {0}', [fmtSessions(total)]);
                break;
            }
          } else {
            detail = worked ? fmtSessions(total) : tr('沒有上班');
          }
          // 非今天：沒上班的淡化顯示
          final dim = !isToday && !worked;

          return Card(
            color: Colors.white,
            margin: EdgeInsets.only(bottom: 8),
            child: Opacity(
              opacity: dim ? 0.5 : 1,
              child: ListTile(
                leading: CircleAvatar(
                  backgroundColor:
                      isToday ? status.color : (worked ? gold : Colors.grey),
                  foregroundColor: Colors.white,
                  child: Text(h.name.isEmpty ? '?' : h.name.substring(0, 1)),
                ),
                title: Text(h.name),
                subtitle: Text(detail),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(tr('{0} 節', [sessionCount(total)]),
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Colors.orange.shade800)),
                    if (isToday) ...[
                      SizedBox(width: 10),
                      StatusChip(status: status),
                    ],
                  ],
                ),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => HostessDetailPage(hostess: h)),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}

// 管理員點進某位小姐看紀錄
class HostessDetailPage extends StatelessWidget {
  final Hostess hostess;
  HostessDetailPage({super.key, required this.hostess});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pageBg,
      appBar: blackBar(hostess.name),
      floatingActionButton: Builder(
        builder: (fabContext) => FloatingActionButton.extended(
          backgroundColor: Colors.black,
          foregroundColor: gold,
          icon: Icon(Icons.add),
          label: Text(tr('新增出勤')),
          onPressed: () => addAttendanceDialog(fabContext, hostess),
        ),
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) => RecordsView(
          hostess: hostess,
          canEdit: true,
          header: [
            Text(tr('手機：{0}', [hostess.phone]),
                style: TextStyle(color: Colors.grey)),
            sectionTitle(tr('今日紀錄')),
            TodayTimeline(hostessId: hostess.id),
            SizedBox(height: 8),
            Text(tr('※ 右下角「新增出勤」可手動補登；每筆右邊可改下班、記台數'),
                style: TextStyle(color: Colors.grey, fontSize: 13)),
            SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}

// 微調小按鈕
Widget _adjChip(String label, VoidCallback onTap) {
  return Padding(
    padding: EdgeInsets.only(right: 4),
    child: InkWell(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          border: Border.all(color: Colors.grey),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(label, style: TextStyle(fontSize: 13)),
      ),
    ),
  );
}

// 管理員：手動新增一筆出勤（選日期、上班、下班時間）
Future<void> addAttendanceDialog(BuildContext context, Hostess hostess) async {
  final now = DateTime.now();
  DateTime date = DateTime(now.year, now.month, now.day);
  TimeOfDay start = TimeOfDay(hour: 21, minute: 0);
  TimeOfDay? end; // 可留空＝還沒下班
  // 台數欄位（可留空）
  final taiZC = TextEditingController();
  final priceZC = TextEditingController(
      text: store.defaultPrice > 0 ? '${store.defaultPrice}' : '');
  final taiCC = TextEditingController();
  final priceCC = TextEditingController(
      text: store.defaultPrice2 > 0 ? '${store.defaultPrice2}' : '');
  int adjust = 0;
  await showDialog(
    context: context,
    builder: (dc) => StatefulBuilder(
      builder: (dc, setD) {
        String two(int n) => n.toString().padLeft(2, '0');
        final tZ = double.tryParse(taiZC.text.trim()) ?? 0;
        final pZ = int.tryParse(priceZC.text.trim()) ?? 0;
        final tC = double.tryParse(taiCC.text.trim()) ?? 0;
        final pC = int.tryParse(priceCC.text.trim()) ?? 0;
        final subtotal = (tZ * pZ).round() + (tC * pC).round() + adjust;
        Widget taiRow(String label, Color color, TextEditingController tc,
            TextEditingController pc) {
          return Padding(
            padding: EdgeInsets.only(top: 8),
            child: Row(
              children: [
                SizedBox(
                    width: 48,
                    child: Text(label,
                        style: TextStyle(
                            color: color, fontWeight: FontWeight.bold))),
                Expanded(
                  child: TextField(
                    controller: tc,
                    keyboardType:
                        TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setD(() {}),
                    decoration: InputDecoration(
                        labelText: tr('台數'),
                        suffixText: tr('台'),
                        isDense: true,
                        border: OutlineInputBorder()),
                  ),
                ),
                SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: pc,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setD(() {}),
                    decoration: InputDecoration(
                        labelText: tr('單價'),
                        prefixText: '\$ ',
                        isDense: true,
                        border: OutlineInputBorder()),
                  ),
                ),
              ],
            ),
          );
        }

        return AlertDialog(
          title: Text(tr('新增出勤')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.event, color: gold),
                title: Text(tr('日期')),
                trailing: Text('${date.month}/${date.day}',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                onTap: () async {
                  final d = await showDatePicker(
                    context: dc,
                    initialDate: date,
                    firstDate: DateTime(now.year - 1),
                    lastDate: DateTime(now.year + 1),
                  );
                  if (d != null) setD(() => date = d);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.login, color: Colors.green),
                title: Text(tr('上班時間')),
                trailing: Text('${two(start.hour)}:${two(start.minute)}',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                onTap: () async {
                  final t = await showTimePicker(context: dc, initialTime: start);
                  if (t != null) setD(() => start = t);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.logout, color: Colors.red),
                title: Text(tr('下班時間')),
                trailing: Text(
                    end == null
                        ? tr('還沒下班')
                        : '${two(end!.hour)}:${two(end!.minute)}',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                onTap: () async {
                  final t = await showTimePicker(
                      context: dc, initialTime: end ?? TimeOfDay(hour: 2, minute: 0));
                  if (t != null) setD(() => end = t);
                },
              ),
              if (end != null)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => setD(() => end = null),
                    child: Text(tr('改成還沒下班')),
                  ),
                ),
              Divider(height: 24),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(tr('台數（可留空，之後再記也行）'),
                    style: TextStyle(color: Colors.grey, fontSize: 13)),
              ),
              taiRow(tr('轉台'), Colors.teal, taiZC, priceZC),
              taiRow(tr('傳播'), Colors.deepPurple, taiCC, priceCC),
              Padding(
                padding: EdgeInsets.only(top: 10),
                child: Row(
                  children: [
                    Text(tr('微調'),
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    SizedBox(width: 8),
                    _adjChip('+50', () => setD(() => adjust += 50)),
                    _adjChip('+100', () => setD(() => adjust += 100)),
                    _adjChip('-50', () => setD(() => adjust -= 50)),
                    _adjChip(tr('歸零'), () => setD(() => adjust = 0)),
                    Spacer(),
                    Text(adjust == 0
                        ? ''
                        : (adjust > 0 ? '+$adjust' : '$adjust')),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.only(top: 10),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(tr('合計 {0}', [fmtMoney(subtotal)]),
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: gold)),
                ),
              ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(dc), child: Text(tr('取消'))),
            TextButton(
              onPressed: () {
                final ci =
                    DateTime(date.year, date.month, date.day, start.hour, start.minute);
                DateTime? co;
                if (end != null) {
                  co = DateTime(
                      date.year, date.month, date.day, end!.hour, end!.minute);
                  if (!co.isAfter(ci)) {
                    co = co.add(const Duration(days: 1)); // 跨夜
                  }
                }
                store.addManualAttendance(hostess.id, ci, co,
                    tai: tZ,
                    price: pZ,
                    taiChuan: tC,
                    priceChuan: pC,
                    adjust: adjust);
                Navigator.pop(dc);
              },
              child: Text(tr('新增')),
            ),
          ],
        );
      },
    ),
  );
}

// 管理員：編輯某一筆的備註
// 台數格式：2 → "2"，1.5 → "1.5"
String fmtTai(double t) {
  if (t == t.roundToDouble()) return t.toInt().toString();
  return t.toString();
}

// 金額格式：1000 → $1,000
String fmtMoney(int n) {
  final s = n.abs().toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return '${n < 0 ? '-' : ''}\$$buf';
}

// 管理員：編輯某一筆的台數（分「轉台」「傳播」兩種，單價自動帶預設值）
Future<void> editTaiDialog(BuildContext context, Attendance a) async {
  // 轉台：單價預設用設定頁的「轉台單價」(defaultPrice)
  final taiZController =
      TextEditingController(text: a.tai > 0 ? fmtTai(a.tai) : '');
  final priceZStart = a.price > 0 ? a.price : store.defaultPrice;
  final priceZController =
      TextEditingController(text: priceZStart > 0 ? '$priceZStart' : '');
  // 傳播：單價預設用設定頁的「傳播單價」(defaultPrice2)
  final taiCController =
      TextEditingController(text: a.taiChuan > 0 ? fmtTai(a.taiChuan) : '');
  final priceCStart = a.priceChuan > 0 ? a.priceChuan : store.defaultPrice2;
  final priceCController =
      TextEditingController(text: priceCStart > 0 ? '$priceCStart' : '');
  int adjust = a.adjust;

  Widget section(String label, Color color, TextEditingController taiC,
      TextEditingController priceC, void Function(void Function()) setD) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.bold, color: color)),
        SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              flex: 5,
              child: TextField(
                controller: taiC,
                keyboardType:
                    TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setD(() {}),
                decoration: InputDecoration(
                  labelText: tr('台數'),
                  suffixText: tr('台'),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            SizedBox(width: 8),
            Expanded(
              flex: 5,
              child: TextField(
                controller: priceC,
                keyboardType: TextInputType.number,
                onChanged: (_) => setD(() {}),
                decoration: InputDecoration(
                  labelText: tr('單價'),
                  prefixText: '\$ ',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  await showDialog(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setD) {
        final taiZ = double.tryParse(taiZController.text.trim()) ?? 0;
        final priceZ = int.tryParse(priceZController.text.trim()) ?? 0;
        final taiC = double.tryParse(taiCController.text.trim()) ?? 0;
        final priceC = int.tryParse(priceCController.text.trim()) ?? 0;
        final subtotal =
            (taiZ * priceZ).round() + (taiC * priceC).round() + adjust;
        return AlertDialog(
          title: Text(tr('記台數')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                section(tr('轉台'), Colors.teal, taiZController, priceZController,
                    setD),
                SizedBox(height: 16),
                section(tr('傳播'), Colors.deepPurple, taiCController,
                    priceCController, setD),
                SizedBox(height: 14),
                Text(tr('微調金額（半台加成等）'),
                    style:
                        TextStyle(fontSize: 14, color: Colors.grey.shade700)),
                SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton(
                        onPressed: () => setD(() => adjust += 50),
                        child: Text('+50')),
                    OutlinedButton(
                        onPressed: () => setD(() => adjust += 100),
                        child: Text('+100')),
                    OutlinedButton(
                        onPressed: () => setD(() => adjust -= 50),
                        child: Text('−50')),
                    TextButton(
                        onPressed: () => setD(() => adjust = 0),
                        child: Text(tr('歸零'))),
                    if (adjust != 0)
                      Text(
                          adjust > 0
                              ? '＋${fmtMoney(adjust)}'
                              : '−${fmtMoney(-adjust)}',
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: adjust > 0 ? Colors.green : Colors.red)),
                  ],
                ),
                SizedBox(height: 16),
                Text(tr('小計：{0}', [fmtMoney(subtotal)]),
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: Colors.green.shade700)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(tr('取消')),
            ),
            TextButton(
              onPressed: () {
                store.setTai(a, taiZ, priceZ, taiC, priceC, adjust);
                Navigator.pop(dialogContext);
              },
              child: Text(tr('儲存')),
            ),
          ],
        );
      },
    ),
  );
}

Future<void> editNoteDialog(BuildContext context, Attendance a) async {
  final controller = TextEditingController(text: a.note);
  await showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(tr('備註')),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLines: 3,
        decoration: InputDecoration(
          hintText: tr('例如：遲到、請假、代班、臨時有事…'),
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(tr('取消')),
        ),
        TextButton(
          onPressed: () {
            store.setNote(a, controller.text);
            Navigator.pop(dialogContext);
          },
          child: Text(tr('儲存')),
        ),
      ],
    ),
  );
}

// 管理員調整上下班時間
// 把 TimeOfDay 併回 clockIn 當天（跨夜就算到隔天），確保下班一定在上班之後
DateTime _combineAfter(DateTime clockIn, TimeOfDay t) {
  var dt = DateTime(clockIn.year, clockIn.month, clockIn.day, t.hour, t.minute);
  while (!dt.isAfter(clockIn)) {
    dt = dt.add(const Duration(days: 1));
  }
  return dt;
}

Future<void> editSessionDialog(BuildContext context, Attendance a) async {
  TimeOfDay picked = a.clockOut != null
      ? TimeOfDay.fromDateTime(a.clockOut!)
      : TimeOfDay.now();
  bool reopened = a.clockOut == null; // true＝目前設為「還沒下班」

  await showDialog(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setD) => AlertDialog(
        title: Text(tr('調整下班')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('上班：{0}', [fmtTime(a.clockIn)]),
                style: TextStyle(fontSize: 16)),
            SizedBox(height: 16),
            Row(
              children: [
                Text(tr('下班：'), style: TextStyle(fontSize: 16)),
                SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final t = await showTimePicker(
                        context: dialogContext,
                        initialTime: picked,
                      );
                      if (t != null) {
                        setD(() {
                          picked = t;
                          reopened = false;
                        });
                      }
                    },
                    child: Text(
                      reopened
                          ? tr('還沒下班（點我設定時間）')
                          : '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}',
                      style: TextStyle(fontSize: 16),
                    ),
                  ),
                ),
              ],
            ),
            SizedBox(height: 8),
            if (!reopened)
              TextButton.icon(
                icon: Icon(Icons.undo, size: 18),
                label: Text(tr('改回還沒下班')),
                onPressed: () => setD(() => reopened = true),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () {
              if (reopened) {
                store.reopenSession(a);
              } else {
                store.setClockOut(a, _combineAfter(a.clockIn, picked));
              }
              Navigator.pop(dialogContext);
            },
            child: Text(tr('儲存')),
          ),
        ],
      ),
    ),
  );
}

// 統計
class AdminStatsView extends StatefulWidget {
  AdminStatsView({super.key});

  @override
  State<AdminStatsView> createState() => _AdminStatsViewState();
}

class _AdminStatsViewState extends State<AdminStatsView> {
  String period = '近 7 天';

  @override
  Widget build(BuildContext context) {
    final today = businessDay(DateTime.now());
    DateTime start;
    DateTime end;
    if (period == '近 7 天') {
      start = DateTime(today.year, today.month, today.day - 6);
      end = DateTime(today.year, today.month, today.day + 1);
    } else if (period == '本月') {
      start = DateTime(today.year, today.month, 1);
      end = DateTime(today.year, today.month, today.day + 1);
    } else {
      start = DateTime(today.year, today.month - 1, 1);
      end = DateTime(today.year, today.month, 1);
    }

    final atts = store.attendances
        .where((a) => inRange(businessDay(a.clockIn), start, end))
        .toList();

    // 每天上班人數（新的在上面）
    final days = <DateTime>[];
    for (var d = DateTime(end.year, end.month, end.day - 1);
        !d.isBefore(start);
        d = DateTime(d.year, d.month, d.day - 1)) {
      days.add(d);
    }
    // 每天上班「人數」= 當天不重複的人數（同一人上兩輪只算一人）
    final dailyCount = {
      for (final d in days)
        d: atts
            .where((a) => businessDay(a.clockIn) == d)
            .map((a) => a.hostessId)
            .toSet()
            .length,
    };
    final maxCount =
        store.approvedHostesses.isEmpty ? 1 : store.approvedHostesses.length;
    final totalPeopleDays =
        dailyCount.values.fold<int>(0, (s, n) => s + n);
    final average = days.isEmpty ? 0 : totalPeopleDays / days.length;

    // 每個人：出勤天數（不重複）＋ 工時合計
    // 工時用 totalWorked「逐營業日」計算，和「今日」頁同一套算法，並處理忘記下班／重疊
    final personal = store.approvedHostesses.map((h) {
      final mine = atts.where((a) => a.hostessId == h.id).toList();
      final byDay = <DateTime, List<Attendance>>{};
      for (final a in mine) {
        byDay.putIfAbsent(businessDay(a.clockIn), () => []).add(a);
      }
      final dayCount = byDay.length;
      var dur = Duration.zero;
      for (final dayAtts in byDay.values) {
        dur += totalWorked(dayAtts);
      }
      return (name: h.name, days: dayCount, dur: dur);
    }).toList()
      ..sort((a, b) => b.dur.compareTo(a.dur));

    // 區間總工時 = 每個人工時加總（和下面每一列一致）
    var rangeTotal = Duration.zero;
    var totalJie = 0;
    for (final p in personal) {
      rangeTotal += p.dur;
      totalJie += sessionCount(p.dur);
    }

    // 工作地點次數
    final placeCount = <String, int>{};
    for (final a in atts) {
      if (a.place.isEmpty) continue;
      placeCount[a.place] = (placeCount[a.place] ?? 0) + 1;
    }
    final places = placeCount.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return ListView(
      padding: EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          children: ['近 7 天', '本月', '上月'].map((p) {
            return ChoiceChip(
              label: Text(tr(p)),
              selected: period == p,
              onSelected: (_) => setState(() => period = p),
            );
          }).toList(),
        ),
        SizedBox(height: 12),
        Row(
          children: [
            statBox(tr('總場次'), tr('{0} 節', [totalJie]), color: gold),
            SizedBox(width: 8),
            statBox(tr('平均每天'), average.toStringAsFixed(1)),
            SizedBox(width: 8),
            statBox(tr('總工時'), fmtDuration(rangeTotal),
                color: Colors.orange),
          ],
        ),

        sectionTitle(tr('每日上班人數')),
        Card(
          color: Colors.white,
          child: Padding(
            padding: EdgeInsets.all(12),
            child: Column(
              children: days.map((d) {
                final n = dailyCount[d]!;
                return Padding(
                  padding: EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      SizedBox(width: 82, child: Text(fmtDate(d))),
                      Expanded(
                        child: LinearProgressIndicator(
                          value: n / maxCount,
                          minHeight: 10,
                          color: gold,
                          backgroundColor: Colors.grey.shade200,
                        ),
                      ),
                      SizedBox(
                        width: 44,
                        child: Text(tr('{0} 人', [n]), textAlign: TextAlign.right),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ),

        sectionTitle(tr('個人統計')),
        Card(
          color: Colors.white,
          child: Column(
            children: [
              ListTile(
                dense: true,
                title: Text(tr('名字'), style: TextStyle(color: Colors.grey)),
                trailing: SizedBox(
                  width: 200,
                  child: Row(
                    children: [
                      Expanded(
                          child: Text(tr('出勤'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.grey))),
                      Expanded(
                          flex: 2,
                          child: Text(tr('節數／工時'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.grey))),
                    ],
                  ),
                ),
              ),
              Divider(height: 1),
              ...personal.map((p) => ListTile(
                    title: Text(p.name),
                    trailing: SizedBox(
                      width: 200,
                      child: Row(
                        children: [
                          Expanded(
                              child: Text(tr('{0} 天', [p.days]),
                                  textAlign: TextAlign.center)),
                          Expanded(
                              flex: 2,
                              child: Text(fmtSessions(p.dur),
                                  textAlign: TextAlign.center)),
                        ],
                      ),
                    ),
                  )),
            ],
          ),
        ),

        sectionTitle(tr('工作地點')),
        Card(
          color: Colors.white,
          child: places.isEmpty
              ? Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(tr('沒有紀錄'), style: TextStyle(color: Colors.grey)),
                )
              : Column(
                  children: places
                      .map((e) => ListTile(
                            leading: Icon(Icons.place,
                                color: Colors.orange),
                            title: Text(store.placeLabel(e.key)),
                            trailing: Text(tr('{0} 次', [e.value]),
                                style: TextStyle(fontSize: 16)),
                          ))
                      .toList(),
                ),
        ),
        SizedBox(height: 24),
      ],
    );
  }
}

// 名單管理
class RosterView extends StatelessWidget {
  RosterView({super.key});

  Widget avatar(Hostess h, Color color) {
    return CircleAvatar(
      backgroundColor: color,
      foregroundColor: Colors.black,
      child: Text(h.name.isEmpty ? '?' : h.name.substring(0, 1)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pending = store.pendingHostesses;
    final approved = store.approvedHostesses;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 88),
      children: [
        // ---------- 待審核 ----------
        if (pending.isNotEmpty) ...[
          Text(tr('新註冊待審核（{0}）', [pending.length]),
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.red)),
          SizedBox(height: 8),
          ...pending.map((h) => Card(
                color: Colors.orange.shade50,
                margin: EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: avatar(h, Colors.orange.shade200),
                  title: Text(h.name),
                  subtitle: Text(h.phone),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: () async {
                          final ok = await confirmDialog(
                              context, tr('拒絕'), tr('確定拒絕「{0}」的註冊？', [h.name]));
                          if (ok) store.removeHostess(h);
                        },
                        child: Text(tr('拒絕'),
                            style: TextStyle(color: Colors.red)),
                      ),
                      ElevatedButton(
                        onPressed: () {
                          store.approveHostess(h);
                          toast(context, tr('已核准「{0}」', [h.name]));
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green,
                          foregroundColor: Colors.white,
                        ),
                        child: Text(tr('核准')),
                      ),
                    ],
                  ),
                ),
              )),
          SizedBox(height: 16),
        ],

        // ---------- 已核准 ----------
        Text(tr('名單（共 {0} 人）', [approved.length]),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        SizedBox(height: 8),
        if (approved.isEmpty)
          Text(tr('還沒有人，按右下角＋新增'),
              style: TextStyle(color: Colors.grey)),
        ...approved.map((h) => Card(
              color: Colors.white,
              margin: EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: avatar(h, gold),
                title: Text(h.name),
                subtitle: Text(h.phone),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: Icon(Icons.edit),
                      onPressed: () => editHostessDialog(context, h),
                    ),
                    IconButton(
                      icon: Icon(Icons.archive_outlined,
                          color: Colors.orange.shade800),
                      tooltip: tr('停用'),
                      onPressed: () async {
                        final ok = await confirmDialog(
                            context,
                            tr('停用'),
                            tr('把「{0}」從名單移除？\n紀錄都會保留，之後可在「已停用」裡查看或復原。',
                                [h.name]));
                        if (ok) store.archiveHostess(h);
                      },
                    ),
                  ],
                ),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => HostessDetailPage(hostess: h)),
                ),
              ),
            )),

        // ---------- 已停用（封存，紀錄保留） ----------
        if (store.archivedHostesses.isNotEmpty) ...[
          SizedBox(height: 20),
          Text(tr('已停用（{0}）', [store.archivedHostesses.length]),
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Colors.grey)),
          Text(tr('已從名單移除，但紀錄保留；點名字可看紀錄'),
              style: TextStyle(fontSize: 13, color: Colors.grey)),
          SizedBox(height: 8),
          ...store.archivedHostesses.map((h) => Card(
                color: Colors.grey.shade100,
                margin: EdgeInsets.only(bottom: 8),
                child: ListTile(
                  leading: avatar(h, Colors.grey.shade400),
                  title: Text(h.name,
                      style: TextStyle(color: Colors.grey.shade700)),
                  subtitle: Text(h.phone),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton.icon(
                        icon: Icon(Icons.restore, size: 18),
                        label: Text(tr('復原')),
                        onPressed: () => store.restoreHostess(h),
                      ),
                      IconButton(
                        icon: Icon(Icons.delete_forever, color: Colors.red),
                        tooltip: tr('永久刪除'),
                        onPressed: () async {
                          final ok = await confirmDialog(
                              context,
                              tr('永久刪除'),
                              tr('永久刪除「{0}」？\n（此帳號會完全消失，無法復原）',
                                  [h.name]));
                          if (ok) store.removeHostess(h);
                        },
                      ),
                    ],
                  ),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => HostessDetailPage(hostess: h)),
                  ),
                ),
              )),
        ],
      ],
    );
  }
}

// 新增／編輯小姐（管理員用）
Future<void> editHostessDialog(BuildContext context, Hostess? h) async {
  final nameController = TextEditingController(text: h?.name ?? '');
  final phoneController = TextEditingController(text: h?.phone ?? '');
  final passwordController = TextEditingController();
  String? error;

  await showDialog(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        title: Text(h == null ? tr('新增小姐') : tr('編輯資料')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                decoration: InputDecoration(labelText: tr('名字／代號')),
              ),
              SizedBox(height: 8),
              TextField(
                controller: phoneController,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(labelText: tr('手機號碼（登入用）')),
              ),
              SizedBox(height: 8),
              TextField(
                controller: passwordController,
                decoration: InputDecoration(
                  labelText: h == null ? tr('密碼（至少 6 碼）') : tr('新密碼（不改請留空）'),
                ),
              ),
              if (error != null)
                Padding(
                  padding: EdgeInsets.only(top: 12),
                  child:
                      Text(error!, style: TextStyle(color: Colors.red)),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () {
              final name = nameController.text.trim();
              final phone = phoneController.text.trim();
              final password = passwordController.text;
              String? e;
              if (name.isEmpty) {
                e = tr('請輸入名字');
              } else if (!RegExp(r'^09\d{8}$').hasMatch(phone)) {
                e = tr('手機號碼格式錯誤（09 開頭，共 10 碼）');
              } else if (h == null && password.length < 6) {
                e = tr('密碼至少 6 碼');
              } else if (h != null &&
                  password.isNotEmpty &&
                  password.length < 6) {
                e = tr('新密碼至少 6 碼');
              } else {
                final other = store.findByPhone(phone);
                if (other != null && other != h) e = tr('這個手機號碼已經有人用了');
              }
              if (e != null) {
                setDialogState(() => error = e);
                return;
              }
              if (h == null) {
                store.addHostess(name, phone, password);
              } else {
                store.updateHostess(h, name, phone, password);
              }
              Navigator.pop(dialogContext);
            },
            child: Text(tr('儲存')),
          ),
        ],
      ),
    ),
  );
}

// ===================================================
// 註冊頁（小姐自己註冊，管理員核准後才能登入）
// ===================================================
class RegisterPage extends StatefulWidget {
  RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final nameController = TextEditingController();
  final phoneController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmController = TextEditingController();
  bool hidePassword = true;

  @override
  void dispose() {
    nameController.dispose();
    phoneController.dispose();
    passwordController.dispose();
    confirmController.dispose();
    super.dispose();
  }

  Future<void> register() async {
    final name = nameController.text.trim();
    final phone = phoneController.text.trim();
    final password = passwordController.text;

    if (name.isEmpty || phone.isEmpty || password.isEmpty) {
      toast(context, tr('請填寫所有欄位'));
      return;
    }
    if (!RegExp(r'^09\d{8}$').hasMatch(phone)) {
      toast(context, tr('手機號碼格式錯誤（09 開頭，共 10 碼）'));
      return;
    }
    if (password.length < 6) {
      toast(context, tr('密碼至少 6 碼'));
      return;
    }
    if (password != confirmController.text) {
      toast(context, tr('兩次輸入的密碼不一樣'));
      return;
    }
    if (store.findByPhone(phone) != null) {
      toast(context, tr('這個手機號碼已經註冊過了'));
      return;
    }

    store.registerHostess(name, phone, password);

    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('註冊成功')),
        content: Text(tr('已送出申請，管理員核准後就可以用手機號碼登入。')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(tr('知道了')),
          ),
        ],
      ),
    );
    if (mounted) Navigator.pop(context); // 回登入頁
  }

  Widget field(String label, TextEditingController controller,
      {bool obscure = false, TextInputType keyboardType = TextInputType.text}) {
    return Padding(
      padding: EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label),
          SizedBox(height: 6),
          TextField(
            controller: controller,
            obscureText: obscure,
            keyboardType: keyboardType,
            decoration: InputDecoration(
              border: OutlineInputBorder(),
              isDense: true,
              filled: true,
              fillColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: pageBg,
      appBar: blackBar(tr('註冊帳號')),
      body: ListView(
        padding: EdgeInsets.all(16),
        children: [
          field(tr('*名字／代號'), nameController),
          field(tr('*手機號碼（之後用來登入）'), phoneController,
              keyboardType: TextInputType.phone),
          field(tr('*密碼（至少 6 碼）'), passwordController, obscure: hidePassword),
          field(tr('*再輸入一次密碼'), confirmController, obscure: hidePassword),
          Row(
            children: [
              Checkbox(
                value: !hidePassword,
                onChanged: (v) => setState(() => hidePassword = !(v ?? false)),
              ),
              Text(tr('顯示密碼')),
            ],
          ),
          SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: register,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.black,
                foregroundColor: gold,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: Text(tr('送出註冊'),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
          ),
          SizedBox(height: 12),
          Text(
            tr('送出後需要管理員核准，核准後才能登入打卡。'),
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey),
          ),
        ],
      ),
    );
  }
}

// ===================================================
// 地圖（管理員）：顯示每位小姐最後一次打卡的位置
// 用免費的 OpenStreetMap，不需要申請金鑰
// ===================================================
class MapView extends StatelessWidget {
  final mapController = MapController();
  MapView({super.key});

  @override
  Widget build(BuildContext context) {
    // 整理每位小姐的位置：上班中且有即時定位就用即時的，否則用今天最後一次打卡位置
    final people = <({
      Hostess h,
      LocationPoint loc,
      bool live,
      DateTime time,
      String label
    })>[];
    for (final h in store.approvedHostesses) {
      final working = store.statusOf(h.id) == WorkStatus.working;
      if (working && h.liveLat != null && h.liveLng != null) {
        people.add((
          h: h,
          loc: LocationPoint(lat: h.liveLat!, lng: h.liveLng!, accuracy: 0),
          live: true,
          time: h.liveAt ?? DateTime.now(),
          label: tr('即時位置')
        ));
      } else {
        final ev = store.lastLocationToday(h.id);
        if (ev != null && ev.loc != null) {
          people.add((
            h: h,
            loc: ev.loc!,
            live: false,
            time: ev.time,
            label: ev.label
          ));
        }
      }
    }

    // 決定地圖中心：優先用店家，其次用第一個人的位置，再不然用預設（台北）
    LatLng center;
    double zoom = 15;
    if (store.hasStoreLocation) {
      center = LatLng(store.storeLat!, store.storeLng!);
    } else if (people.isNotEmpty) {
      center = LatLng(people.first.loc.lat, people.first.loc.lng);
    } else {
      center = LatLng(25.0330, 121.5654); // 台北
      zoom = 12;
    }

    final markers = <Marker>[];

    // 店家位置（金色店鋪圖示）
    if (store.hasStoreLocation) {
      markers.add(Marker(
        point: LatLng(store.storeLat!, store.storeLng!),
        width: 120,
        height: 60,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.store, color: gold, size: 36),
            Container(
              padding: EdgeInsets.symmetric(horizontal: 4),
              color: Colors.white70,
              child: Text(tr('店家'),
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ));
    }

    // 每位小姐
    for (final p in people) {
      final loc = p.loc;
      final status = store.statusOf(p.h.id);
      markers.add(Marker(
        point: LatLng(loc.lat, loc.lng),
        width: 140,
        height: 64,
        child: GestureDetector(
          onTap: () => showDialog(
            context: context,
            builder: (c) => AlertDialog(
              title: Text(p.h.name),
              content: Text(
                '${p.live ? "🟢 即時位置" : p.label}\n'
                '${fmtTime(p.time)}・${locationText(loc)}',
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(c);
                    openMap(loc.lat, loc.lng);
                  },
                  child: Text(tr('在 Google 地圖開啟')),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: Text(tr('關閉')),
                ),
              ],
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: status.color,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(p.live ? '🟢 ${p.h.name}' : p.h.name,
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold)),
              ),
              Icon(Icons.location_on, color: status.color, size: 32),
            ],
          ),
        ),
      ));
    }

    return Stack(
      children: [
        FlutterMap(
          mapController: mapController,
          options: MapOptions(initialCenter: center, initialZoom: zoom),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.jinjue.attendance',
            ),
            // 店家允許範圍的圓圈
            if (store.hasStoreLocation)
              CircleLayer(
                circles: [
                  CircleMarker(
                    point: LatLng(store.storeLat!, store.storeLng!),
                    radius: store.radius,
                    useRadiusInMeter: true,
                    color: gold.withValues(alpha: 0.12),
                    borderColor: gold,
                    borderStrokeWidth: 1.5,
                  ),
                ],
              ),
            MarkerLayer(markers: markers),
          ],
        ),

        // 上方說明條
        Positioned(
          top: 8,
          left: 8,
          right: 8,
          child: Card(
            color: Colors.white.withValues(alpha: 0.92),
            child: Padding(
              padding: EdgeInsets.all(10),
              child: Text(
                people.isEmpty
                    ? tr('今天還沒有人打卡定位')
                    : tr('🟢＝即時位置（App 開著才會更新）｜共 {0} 位', [people.length]),
                style: TextStyle(fontSize: 13),
              ),
            ),
          ),
        ),

        // 回到店家 / 定位中心
        Positioned(
          right: 12,
          bottom: 12,
          child: FloatingActionButton.small(
            backgroundColor: Colors.white,
            foregroundColor: Colors.black,
            onPressed: () => mapController.move(center, zoom),
            child: Icon(Icons.my_location),
          ),
        ),
      ],
    );
  }
}

// ===================================================
// 店家位置設定（管理員）
// ===================================================
class StoreSettingsPage extends StatefulWidget {
  StoreSettingsPage({super.key});

  @override
  State<StoreSettingsPage> createState() => _StoreSettingsPageState();
}

class _StoreSettingsPageState extends State<StoreSettingsPage> {
  late final latController =
      TextEditingController(text: store.storeLat?.toString() ?? '');
  late final lngController =
      TextEditingController(text: store.storeLng?.toString() ?? '');
  late final radiusController =
      TextEditingController(text: store.radius.round().toString());
  late final priceController = TextEditingController(
      text: store.defaultPrice > 0 ? '${store.defaultPrice}' : '');
  late final price2Controller = TextEditingController(
      text: store.defaultPrice2 > 0 ? '${store.defaultPrice2}' : '');
  late bool requireInRange = store.requireInRange;
  String? accuracyNote;

  @override
  void dispose() {
    latController.dispose();
    lngController.dispose();
    radiusController.dispose();
    priceController.dispose();
    price2Controller.dispose();
    super.dispose();
  }

  Future<void> useCurrentLocation() async {
    final loc = await getCurrentLocation(context);
    if (loc == null || !mounted) return;
    setState(() {
      latController.text = loc.lat.toStringAsFixed(6);
      lngController.text = loc.lng.toStringAsFixed(6);
      accuracyNote = tr('本次定位誤差約 {0} 公尺{1}', [loc.accuracy.round(), loc.accuracy > 50 ? tr('，建議到窗邊或門口再定位一次') : '']);
    });
  }

  void save() {
    final latText = latController.text.trim();
    final lngText = lngController.text.trim();
    final radius = double.tryParse(radiusController.text.trim());

    if (radius == null || radius < 10 || radius > 5000) {
      toast(context, tr('範圍請輸入 10 ～ 5000 公尺'));
      return;
    }

    double? lat;
    double? lng;
    if (latText.isNotEmpty || lngText.isNotEmpty) {
      lat = double.tryParse(latText);
      lng = double.tryParse(lngText);
      if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) {
        toast(context, tr('座標格式錯誤'));
        return;
      }
    }

    store.setStoreSettings(lat, lng, radius, requireInRange);
    store.setDefaultPrice(int.tryParse(priceController.text.trim()) ?? 0,
        int.tryParse(price2Controller.text.trim()) ?? 0);
    toast(context, lat == null ? tr('已儲存（未設定店家位置）') : tr('店家位置已儲存'));
    Navigator.pop(context);
  }

  void clearLocation() {
    setState(() {
      latController.clear();
      lngController.clear();
      accuracyNote = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final lat = double.tryParse(latController.text.trim());
    final lng = double.tryParse(lngController.text.trim());

    return Scaffold(
      backgroundColor: pageBg,
      appBar: blackBar(tr('設定')),
      body: ListView(
        padding: EdgeInsets.all(16),
        children: [
          Card(
            color: Colors.white,
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('方法一：站在店裡，用手機定位'),
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  SizedBox(height: 8),
                  bigButton(tr('用我現在的位置'), Icons.my_location, gold,
                      useCurrentLocation),
                  if (accuracyNote != null) ...[
                    SizedBox(height: 8),
                    Text(accuracyNote!,
                        style: TextStyle(color: Colors.grey)),
                  ],
                  SizedBox(height: 20),
                  Text(tr('方法二：手動輸入座標'),
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  SizedBox(height: 4),
                  Text(tr('在 Google 地圖長按店家位置，上方會出現座標，複製貼上即可。'),
                      style: TextStyle(color: Colors.grey)),
                  SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: latController,
                          keyboardType: TextInputType.numberWithOptions(
                              decimal: true, signed: true),
                          decoration: InputDecoration(
                            labelText: tr('緯度（例如 25.033）'),
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: lngController,
                          keyboardType: TextInputType.numberWithOptions(
                              decimal: true, signed: true),
                          decoration: InputDecoration(
                            labelText: tr('經度（例如 121.565）'),
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 8),
                  Row(
                    children: [
                      if (lat != null && lng != null)
                        TextButton.icon(
                          onPressed: () => openMap(lat, lng),
                          icon: Icon(Icons.map),
                          label: Text(tr('在地圖確認')),
                        ),
                      Spacer(),
                      TextButton(
                        onPressed: clearLocation,
                        child: Text(tr('清除位置'),
                            style: TextStyle(color: Colors.red)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 12),
          Card(
            color: Colors.white,
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('打卡規則'),
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  SizedBox(height: 12),
                  TextField(
                    controller: radiusController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: tr('允許範圍（公尺）'),
                      helperText: tr('建議 100～200，室內 GPS 常有幾十公尺誤差'),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('上班打卡必須在範圍內')),
                    subtitle: Text(tr('關閉的話，只記錄位置、不擋打卡')),
                    value: requireInRange,
                    onChanged: (v) => setState(() => requireInRange = v),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 16),
          Card(
            color: Colors.white,
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('台數計費'),
                      style: TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold)),
                  SizedBox(height: 12),
                  TextField(
                    controller: priceController,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: tr('轉台 每台單價'),
                      prefixText: '\$ ',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  SizedBox(height: 12),
                  TextField(
                    controller: price2Controller,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: tr('傳播 每台單價'),
                      prefixText: '\$ ',
                      helperText: tr('記台數時，轉台／傳播會各自自動帶入這裡的單價'),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: ElevatedButton(
              onPressed: save,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.black,
                foregroundColor: gold,
              ),
              child: Text(tr('儲存設定'),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ),
          ),

          SizedBox(height: 16),
          // 測試 Discord 通知：按一下直接發一則測試訊息，並把結果顯示出來
          SizedBox(
            width: double.infinity,
            height: 48,
            child: OutlinedButton.icon(
              icon: Icon(Icons.notifications_active, color: gold),
              label: Text('測試 Discord 通知',
                  style: TextStyle(
                      color: gold,
                      fontSize: 16,
                      fontWeight: FontWeight.bold)),
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.black,
                side: BorderSide(color: gold),
              ),
              onPressed: () async {
                final t = fmtTime(DateTime.now());
                final err =
                    await sendDiscordNotify('✅ 測試通知　$t（在設定頁按測試按鈕）');
                if (!context.mounted) return;
                showDialog(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: Text(err.isEmpty ? '✅ 已送出' : '❌ 送不出去'),
                    content: Text(err.isEmpty
                        ? '已經發到 Discord，去頻道看看有沒有收到訊息。\n如果頻道有收到，代表通知功能正常。'
                        : '失敗原因：\n$err'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: Text(tr('關閉')),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),

          SizedBox(height: 24),
        ],
      ),
    );
  }
}

// 新增／改名外出地點（index 為 null 代表新增）
Future<void> editPlaceDialog(BuildContext context, int? index) async {
  final zhName = index == null ? '' : store.commonPlaces[index];
  final controller = TextEditingController(text: zhName);
  final thaiController =
      TextEditingController(text: index == null ? '' : (store.placeThai[zhName] ?? ''));
  String? error;

  await showDialog(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        title: Text(index == null ? tr('新增地點') : tr('修改地點')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              decoration: InputDecoration(
                labelText: tr('地點名稱（中文）'),
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            SizedBox(height: 8),
            TextField(
              controller: thaiController,
              decoration: InputDecoration(
                labelText: tr('泰文名稱（給泰國小姐看）'),
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
            if (error != null)
              Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(error!, style: TextStyle(color: Colors.red)),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr('取消')),
          ),
          TextButton(
            onPressed: () {
              final name = controller.text.trim();
              final thai = thaiController.text.trim();
              if (name.isEmpty) {
                setDialogState(() => error = tr('請輸入地點名稱'));
                return;
              }
              final ok = index == null
                  ? store.addPlace(name, thai)
                  : store.renamePlace(index, name, thai);
              if (!ok) {
                setDialogState(() => error = tr('這個地點已經在清單裡了'));
                return;
              }
              Navigator.pop(dialogContext);
            },
            child: Text(tr('儲存')),
          ),
        ],
      ),
    ),
  );
}

// ===================================================
// 泰文翻譯表（左邊中文，右邊泰文）
// 要改泰文翻譯就改這裡，左邊的中文不要動
// ===================================================
const Map<String, String> thaiText = {
  '記住帳號密碼':
      'จำบัญชีและรหัสผ่าน',
  '設定':
      'ตั้งค่า',
  '尚未設定泰文名':
      'ยังไม่ได้ตั้งชื่อภาษาไทย',
  '地點名稱（中文）':
      'ชื่อสถานที่（จีน）',
  '泰文名稱（給泰國小姐看）':
      'ชื่อภาษาไทย（สำหรับพนักงานไทย）',
  '未上班':
      'ยังไม่เข้างาน',
  '工作中':
      'กำลังทำงาน',
  '上班：{0}':
      'เข้างาน：{0}',
  '下班':
      'เลิกงาน',
  '上班成功：{0} {1}':
      'เข้างานสำเร็จ：{0} {1}',
  '上班（選地點開始）':
      'เข้างาน（เลือกสถานที่เพื่อเริ่ม）',
  '下班（結束）':
      'เลิกงาน（จบ）',
  '確定要下班結束了嗎？':
      'ต้องการเลิกงานใช่ไหม？',
  '下班成功，辛苦了！{0}':
      'เลิกงานสำเร็จ ขอบคุณที่ทำงานหนักนะ！{0}',
  '目前已下班，辛苦了！':
      'ตอนนี้เลิกงานแล้ว ขอบคุณที่ทำงานหนักนะ！',
  '再上班（新的一節）':
      'เข้างานอีกครั้ง（รอบใหม่）',
  '{0}・上班 {1}・已上班 {2}':
      '{0}・เข้างาน {1}・ทำงานแล้ว {2}',
  '{0} 節':
      '{0} รอบ',
  '今日場次':
      'รอบวันนี้',
  '尚未上班':
      'ยังไม่เข้างาน',
  '工作中：{0}・上班 {1}・已上班 {2}{3}':
      'กำลังทำงาน：{0}・เข้างาน {1}・ทำงานแล้ว {2}{3}',
  '\n⚠ 上班不在店家範圍':
      '\n⚠ เข้างานนอกบริเวณร้าน',
  '今日 {0} 節・工時合計 {1}':
      'วันนี้ {0} รอบ・ชั่วโมงรวม {1}',
  '場次':
      'รอบ',
  '總場次':
      'รอบทั้งหมด',
  '工作地點':
      'สถานที่ทำงาน',
  '沒有紀錄':
      'ไม่มีบันทึก',
  '工時':
      'ชั่วโมงทำงาน',
  '新增':
      'เพิ่ม',
  '{0} 小時 {1} 分':
      '{0} ชม. {1} น.',
  '{0} 分':
      '{0} น.',
  '總工時':
      'ชั่วโมงทำงานรวม',
  '{0} 上班中・已上班 {1}':
      '{0} กำลังทำงาน・ทำงานแล้ว {1}',
  '{0} ～ {1}・工時 {2}':
      '{0} ～ {1}・ชั่วโมงทำงาน {2}',
  '上班 {0}・已上班 {1}':
      'เข้างาน {0}・ทำงานแล้ว {1}',
  '上班 {0}・已上班 {1}・外出 {2} 次{3}':
      'เข้างาน {0}・ทำงานแล้ว {1}・ออกนอกร้าน {2} ครั้ง{3}',
  '外出中：{0}（{1} 出發）・已上班 {2}':
      'ออกนอกร้าน：{0}（ออกเดินทาง {1}）・ทำงานแล้ว {2}',
  '{0} ～ {1}・工時 {2}・外出 {3} 次{4}':
      '{0} ～ {1}・ชั่วโมงทำงาน {2}・ออกนอกร้าน {3} ครั้ง{4}',
  '還沒有外出地點，請管理員先設定':
      'ยังไม่มีสถานที่ออกนอกร้าน กรุณาให้ผู้ดูแลตั้งค่าก่อน',
  '請選擇外出地點':
      'กรุณาเลือกสถานที่ออกนอกร้าน',
  '外出地點清單':
      'รายการสถานที่ออกนอกร้าน',
  '小姐外出時從這個清單點選，不用自己打字':
      'เมื่อออกนอกร้าน พนักงานเลือกจากรายการนี้ ไม่ต้องพิมพ์เอง',
  '還沒有地點，按右上角新增':
      'ยังไม่มีสถานที่ กดเพิ่มที่มุมขวาบน',
  '確定要刪除「{0}」嗎？':
      'ต้องการลบ「{0}」ใช่ไหม？',
  '新增地點':
      'เพิ่มสถานที่',
  '修改地點':
      'แก้ไขสถานที่',
  '地點名稱':
      'ชื่อสถานที่',
  '請輸入地點名稱':
      'กรุณากรอกชื่อสถานที่',
  '這個地點已經在清單裡了':
      'สถานที่นี้มีอยู่ในรายการแล้ว',
  '地圖':
      'แผนที่',
  '店家':
      'ร้าน',
  '在 Google 地圖開啟':
      'เปิดใน Google Maps',
  '關閉':
      'ปิด',
  '今天還沒有人打卡定位':
      'วันนี้ยังไม่มีใครลงเวลาพร้อมตำแหน่ง',
  '顯示 {0} 位的最後打卡位置（非即時追蹤）':
      'แสดงตำแหน่งลงเวลาล่าสุดของ {0} คน（ไม่ใช่การติดตามแบบเรียลไทม์）',
  '再上班（新的一輪）':
      'เข้างานอีกครั้ง（รอบใหม่）',
  '請輸入外出地點':
      'กรุณากรอกสถานที่ออกนอกร้าน',
  '請輸入地點':
      'กรุณากรอกสถานที่',
  '最近去過':
      'ไปล่าสุด',
  '取消':
      'ยกเลิก',
  '確定':
      'ตกลง',
  '登出':
      'ออกจากระบบ',
  '確定要登出嗎？':
      'ต้องการออกจากระบบใช่ไหม？',
  '未到':
      'ยังไม่มา',
  '在店':
      'อยู่ร้าน',
  '外出中':
      'ออกนอกร้าน',
  '已下班':
      'เลิกงานแล้ว',
  '上班打卡':
      'ลงเวลาเข้างาน',
  '下班打卡':
      'ลงเวลาเลิกงาน',
  '外出：{0}':
      'ออกนอกร้าน：{0}',
  '回店':
      'กลับร้าน',
  '（已刪除）':
      '（ถูกลบแล้ว）',
  '定位中，請稍候…':
      'กำลังหาตำแหน่ง กรุณารอสักครู่…',
  '沒有定位權限，請到手機設定允許使用位置':
      'ไม่ได้รับสิทธิ์ใช้ตำแหน่ง กรุณาไปที่การตั้งค่าโทรศัพท์และอนุญาตการใช้ตำแหน่ง',
  '定位失敗：請確認手機定位已開啟，並允許 Safari 使用位置':
      'หาตำแหน่งไม่สำเร็จ：กรุณาเปิดบริการตำแหน่งในโทรศัพท์ และอนุญาตให้ Safari ใช้ตำแหน่ง',
  '沒有定位':
      'ไม่มีตำแหน่ง',
  '已記錄位置':
      'บันทึกตำแหน่งแล้ว',
  '距離店家 {0} 公尺':
      'ห่างจากร้าน {0} เมตร',
  '（訊號弱，誤差約 {0} 公尺）':
      '（สัญญาณอ่อน คลาดเคลื่อนประมาณ {0} เมตร）',
  '打卡定位說明':
      'คำอธิบายการบันทึกตำแหน่ง',
  '按打卡按鈕（上班、外出、回店、下班）時，會記錄你當下的位置。\n\n・只在按下打卡的那一刻記錄，不會持續追蹤\n・用途：確認出勤\n・管理員可以查看你的打卡位置\n\n按「同意」後，手機會詢問是否允許使用位置，請按「允許」。':
      'เมื่อกดปุ่มลงเวลา（เข้างาน ออกนอกร้าน กลับร้าน เลิกงาน）ระบบจะบันทึกตำแหน่งของคุณในขณะนั้น\n\n・บันทึกเฉพาะตอนที่กดปุ่มเท่านั้น ไม่ได้ติดตามตลอดเวลา\n・วัตถุประสงค์：ยืนยันการมาทำงาน\n・ผู้ดูแลสามารถดูตำแหน่งที่คุณลงเวลาได้\n\nหลังจากกด「ยินยอม」โทรศัพท์จะถามว่าอนุญาตให้ใช้ตำแหน่งหรือไม่ กรุณากด「อนุญาต」',
  '不同意':
      'ไม่ยินยอม',
  '同意':
      'ยินยอม',
  '請輸入帳號和密碼':
      'กรุณากรอกบัญชีและรหัสผ่าน',
  '密碼至少 6 碼':
      'รหัสผ่านอย่างน้อย 6 ตัว',
  '管理員帳號或密碼錯誤':
      'บัญชีหรือรหัสผ่านผู้ดูแลไม่ถูกต้อง',
  '查無此手機號碼，請先註冊':
      'ไม่พบเบอร์โทรนี้ กรุณาสมัครสมาชิกก่อน',
  '密碼錯誤':
      'รหัสผ่านไม่ถูกต้อง',
  '帳號審核中，請等管理員核准':
      'บัญชีอยู่ระหว่างตรวจสอบ กรุณารอผู้ดูแลอนุมัติ',
  '出勤管理系統':
      'ระบบบันทึกเวลาทำงาน',
  '小姐登入':
      'เข้าสู่ระบบพนักงาน',
  '管理員':
      'ผู้ดูแล',
  '管理員帳號':
      'บัญชีผู้ดูแล',
  '手機號碼':
      'เบอร์โทรศัพท์',
  '密碼':
      'รหัสผ่าน',
  '登入':
      'เข้าสู่ระบบ',
  '還沒有帳號？':
      'ยังไม่มีบัญชี？',
  '註冊':
      'สมัครสมาชิก',
  '連線中…':
      'กำลังเชื่อมต่อ…',
  '連不上雲端資料庫':
      'เชื่อมต่อฐานข้อมูลคลาวด์ไม่ได้',
  '請確認已在 Firebase 開啟 Firestore 資料庫（測試模式）':
      'กรุณาตรวจสอบว่าเปิด Firestore ใน Firebase แล้ว（โหมดทดสอบ）',
  '打卡':
      'ลงเวลา',
  '我的紀錄':
      'ประวัติของฉัน',
  '（已記錄位置）':
      '（บันทึกตำแหน่งแล้ว）',
  '需要定位才能上班打卡':
      'ต้องใช้ตำแหน่งจึงจะลงเวลาเข้างานได้',
  '不在店家範圍內':
      'ไม่ได้อยู่ในบริเวณร้าน',
  '你目前距離店家約 {0} 公尺，要在 {1} 公尺內才能上班打卡。':
      'ตอนนี้คุณอยู่ห่างจากร้านประมาณ {0} เมตร ต้องอยู่ในระยะ {1} เมตรจึงจะลงเวลาเข้างานได้',
  '知道了':
      'รับทราบ',
  '上班打卡成功 {0}{1}':
      'ลงเวลาเข้างานสำเร็จ {0}{1}',
  '外出：{0}{1}':
      'ออกนอกร้าน：{0}{1}',
  '已回店{0}':
      'กลับร้านแล้ว{0}',
  '下班打卡成功，辛苦了！{0}':
      'ลงเวลาเลิกงานสำเร็จ ขอบคุณที่ทำงานหนักนะ！{0}',
  '需在店家 {0} 公尺內打卡':
      'ต้องอยู่ในระยะ {0} เมตรจากร้านจึงจะลงเวลาได้',
  '外出':
      'ออกนอกร้าน',
  '確定要下班了嗎？':
      'ต้องการเลิกงานใช่ไหม？',
  '直接下班':
      'เลิกงานเลย',
  '外出中直接下班？':
      'เลิกงานเลยระหว่างออกนอกร้าน？',
  '今天已下班，辛苦了！':
      'วันนี้เลิกงานแล้ว ขอบคุณที่ทำงานหนักนะ！',
  '{0}，你好':
      'สวัสดี {0}',
  '今天 {0}':
      'วันนี้ {0}',
  '前往：{0}（{1} 出發）':
      'ไปที่：{0}（ออกเดินทาง {1}）',
  '今日紀錄':
      'บันทึกวันนี้',
  '要去哪裡？':
      'จะไปที่ไหน？',
  '或輸入其他地點':
      'หรือพิมพ์สถานที่อื่น',
  '出發':
      'ออกเดินทาง',
  '今天還沒有紀錄':
      'วันนี้ยังไม่มีบันทึก',
  '📍 {0}（點我看地圖）':
      '📍 {0}（แตะเพื่อดูแผนที่）',
  '{0} 月統計':
      'สถิติเดือน {0}',
  '出勤':
      'มาทำงาน',
  '{0} 天':
      '{0} วัน',
  '{0} 次':
      '{0} ครั้ง',
  '出勤明細':
      'รายละเอียดการทำงาน',
  '這個月還沒有出勤紀錄':
      'เดือนนี้ยังไม่มีบันทึกการทำงาน',
  '上班中':
      'กำลังทำงาน',
  '沒有外出':
      'ไม่ได้ออกนอกร้าน',
  '外出 {0} 次：{1}':
      'ออกนอกร้าน {0} ครั้ง：{1}',
  '{0} 管理':
      '{0} ผู้ดูแล',
  '店家位置設定':
      'ตั้งค่าตำแหน่งร้าน',
  '今日':
      'วันนี้',
  '統計':
      'สถิติ',
  '名單':
      'รายชื่อ',
  '今日 {0}':
      'วันนี้ {0}',
  '今日上班':
      'มาทำงานวันนี้',
  '{0} 人':
      '{0} คน',
  '今日外出':
      'ออกนอกร้านวันนี้',
  '每個人目前狀態':
      'สถานะปัจจุบันของแต่ละคน',
  '尚未打卡':
      'ยังไม่ได้ลงเวลา',
  '\n⚠ 上班打卡不在店家範圍':
      '\n⚠ ลงเวลาเข้างานนอกบริเวณร้าน',
  '上班 {0}・外出 {1} 次{2}':
      'เข้างาน {0}・ออกนอกร้าน {1} ครั้ง{2}',
  '外出中：{0}（{1} 出發）':
      'ออกนอกร้าน：{0}（ออกเดินทาง {1}）',
  '{0} ～ {1}・外出 {2} 次{3}':
      '{0} ～ {1}・ออกนอกร้าน {2} ครั้ง{3}',
  '手機：{0}':
      'เบอร์โทร：{0}',
  '出勤人次':
      'จำนวนครั้งที่มาทำงาน',
  '平均每天':
      'เฉลี่ยต่อวัน',
  '外出次數':
      'จำนวนครั้งออกนอกร้าน',
  '每日上班人數':
      'จำนวนคนมาทำงานรายวัน',
  '個人統計':
      'สถิติรายบุคคล',
  '名字':
      'ชื่อ',
  '外出地點':
      'สถานที่ออกนอกร้าน',
  '沒有外出紀錄':
      'ไม่มีบันทึกการออกนอกร้าน',
  '新註冊待審核（{0}）':
      'สมัครใหม่รออนุมัติ（{0}）',
  '拒絕':
      'ปฏิเสธ',
  '確定拒絕「{0}」的註冊？':
      'ต้องการปฏิเสธการสมัครของ「{0}」ใช่ไหม？',
  '已核准「{0}」':
      'อนุมัติ「{0}」แล้ว',
  '核准':
      'อนุมัติ',
  '名單（共 {0} 人）':
      'รายชื่อ（ทั้งหมด {0} คน）',
  '還沒有人，按右下角＋新增':
      'ยังไม่มีรายชื่อ กด＋ที่มุมขวาล่างเพื่อเพิ่ม',
  '刪除':
      'ลบ',
  '確定要刪除「{0}」嗎？\n（過去的紀錄會保留）':
      'ต้องการลบ「{0}」ใช่ไหม？\n（บันทึกที่ผ่านมาจะยังเก็บไว้）',
  '新增小姐':
      'เพิ่มพนักงาน',
  '編輯資料':
      'แก้ไขข้อมูล',
  '名字／代號':
      'ชื่อ／ชื่อเล่น',
  '手機號碼（登入用）':
      'เบอร์โทรศัพท์（ใช้เข้าสู่ระบบ）',
  '密碼（至少 6 碼）':
      'รหัสผ่าน（อย่างน้อย 6 ตัว）',
  '新密碼（不改請留空）':
      'รหัสผ่านใหม่（ถ้าไม่เปลี่ยนให้เว้นว่าง）',
  '請輸入名字':
      'กรุณากรอกชื่อ',
  '手機號碼格式錯誤（09 開頭，共 10 碼）':
      'รูปแบบเบอร์โทรไม่ถูกต้อง（ขึ้นต้นด้วย 09 รวม 10 หลัก）',
  '新密碼至少 6 碼':
      'รหัสผ่านใหม่อย่างน้อย 6 ตัว',
  '這個手機號碼已經有人用了':
      'เบอร์โทรนี้มีคนใช้แล้ว',
  '儲存':
      'บันทึก',
  '請填寫所有欄位':
      'กรุณากรอกข้อมูลให้ครบทุกช่อง',
  '兩次輸入的密碼不一樣':
      'รหัสผ่านทั้งสองครั้งไม่ตรงกัน',
  '這個手機號碼已經註冊過了':
      'เบอร์โทรนี้สมัครไว้แล้ว',
  '註冊成功':
      'สมัครสำเร็จ',
  '已送出申請，管理員核准後就可以用手機號碼登入。':
      'ส่งคำขอแล้ว เมื่อผู้ดูแลอนุมัติ จะเข้าสู่ระบบด้วยเบอร์โทรได้',
  '註冊帳號':
      'สมัครบัญชี',
  '*名字／代號':
      '*ชื่อ／ชื่อเล่น',
  '*手機號碼（之後用來登入）':
      '*เบอร์โทรศัพท์（ใช้เข้าสู่ระบบภายหลัง）',
  '*密碼（至少 6 碼）':
      '*รหัสผ่าน（อย่างน้อย 6 ตัว）',
  '*再輸入一次密碼':
      '*กรอกรหัสผ่านอีกครั้ง',
  '顯示密碼':
      'แสดงรหัสผ่าน',
  '送出註冊':
      'ส่งใบสมัคร',
  '送出後需要管理員核准，核准後才能登入打卡。':
      'หลังส่งต้องรอผู้ดูแลอนุมัติ จึงจะเข้าสู่ระบบและลงเวลาได้',
  '，建議到窗邊或門口再定位一次':
      ' แนะนำให้ไปที่ริมหน้าต่างหรือหน้าประตูแล้วหาตำแหน่งอีกครั้ง',
  '本次定位誤差約 {0} 公尺{1}':
      'ครั้งนี้คลาดเคลื่อนประมาณ {0} เมตร{1}',
  '範圍請輸入 10 ～ 5000 公尺':
      'กรุณากรอกระยะ 10 ～ 5000 เมตร',
  '座標格式錯誤':
      'รูปแบบพิกัดไม่ถูกต้อง',
  '已儲存（未設定店家位置）':
      'บันทึกแล้ว（ยังไม่ได้ตั้งตำแหน่งร้าน）',
  '店家位置已儲存':
      'บันทึกตำแหน่งร้านแล้ว',
  '方法一：站在店裡，用手機定位':
      'วิธีที่ 1：ยืนอยู่ในร้าน แล้วใช้โทรศัพท์หาตำแหน่ง',
  '用我現在的位置':
      'ใช้ตำแหน่งปัจจุบันของฉัน',
  '方法二：手動輸入座標':
      'วิธีที่ 2：กรอกพิกัดเอง',
  '在 Google 地圖長按店家位置，上方會出現座標，複製貼上即可。':
      'ใน Google Maps กดค้างที่ตำแหน่งร้าน พิกัดจะแสดงด้านบน คัดลอกมาวางได้เลย',
  '緯度（例如 25.033）':
      'ละติจูด（เช่น 25.033）',
  '經度（例如 121.565）':
      'ลองจิจูด（เช่น 121.565）',
  '在地圖確認':
      'ตรวจสอบบนแผนที่',
  '清除位置':
      'ล้างตำแหน่ง',
  '打卡規則':
      'กฎการลงเวลา',
  '允許範圍（公尺）':
      'ระยะที่อนุญาต（เมตร）',
  '建議 100～200，室內 GPS 常有幾十公尺誤差':
      'แนะนำ 100～200 เพราะ GPS ในอาคารมักคลาดเคลื่อนหลายสิบเมตร',
  '上班打卡必須在範圍內':
      'ลงเวลาเข้างานต้องอยู่ในระยะที่กำหนด',
  '關閉的話，只記錄位置、不擋打卡':
      'ถ้าปิด จะบันทึกตำแหน่งอย่างเดียว ไม่บล็อกการลงเวลา',
  '儲存設定':
      'บันทึกการตั้งค่า',
  '近 7 天':
      '7 วันล่าสุด',
  '本月':
      'เดือนนี้',
  '上月':
      'เดือนที่แล้ว',
};
