import 'dart:async';
import 'dart:io' show Platform;
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_background/flutter_background.dart';
import 'package:permission_handler/permission_handler.dart';

const kUrl = String.fromEnvironment('SUPABASE_URL');
const kKey = String.fromEnvironment('SUPABASE_ANON_KEY');
const kTurn = String.fromEnvironment('TURN_URL');
const kTurnU = String.fromEnvironment('TURN_USER');
const kTurnP = String.fromEnvironment('TURN_PASS');
const bg = Color(0xFF15131D), side = Color(0xFF1D1A28), card = Color(0xFF262236), accent = Color(0xFF7C5CFF), dim = Color(0xFF9A94B4);
SupabaseClient get sb => Supabase.instance.client;
String mailOf(String u) => '$u@hush.chat';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kUrl.isNotEmpty) await Supabase.initialize(url: kUrl, anonKey: kKey);
  runApp(MaterialApp(
    title: 'Hush',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true, brightness: Brightness.dark, scaffoldBackgroundColor: bg,
      colorScheme: const ColorScheme.dark(primary: accent, surface: side),
      inputDecorationTheme: InputDecorationTheme(filled: true, fillColor: card,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none))),
    home: kUrl.isEmpty
      ? const Scaffold(body: Center(child: Text('Missing SUPABASE_URL / SUPABASE_ANON_KEY build secrets')))
      : StreamBuilder<AuthState>(stream: sb.auth.onAuthStateChange,
          builder: (_, __) => sb.auth.currentSession == null ? const AuthPage() : const HomePage()),
  ));
}

Widget avatar(String n, [double r = 18]) => CircleAvatar(radius: r, backgroundColor: accent,
  child: Text(n.isEmpty ? '?' : n[0].toUpperCase(), style: TextStyle(color: Colors.white, fontSize: r * .9)));

// ---------------- Login / Register ----------------
class AuthPage extends StatefulWidget {
  const AuthPage({super.key});
  @override
  State<AuthPage> createState() => _AuthState();
}

class _AuthState extends State<AuthPage> {
  final u = TextEditingController(), p = TextEditingController();
  bool reg = false, busy = false;
  String? err;

  Future<void> go() async {
    final name = u.text.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9_.]{3,20}$').hasMatch(name)) return setState(() => err = 'Username: 3-20 letters, numbers, _ or .');
    if (p.text.length < 6) return setState(() => err = 'Password needs 6+ characters');
    setState(() { busy = true; err = null; });
    try {
      if (reg) {
        final t = await sb.from('profiles').select('id').eq('username', name).maybeSingle();
        if (t != null) throw 'Username already taken';
        final r = await sb.auth.signUp(email: mailOf(name), password: p.text, data: {'username': name});
        if (r.session == null) throw 'Turn off "Confirm email" in Supabase Auth settings';
      } else {
        await sb.auth.signInWithPassword(email: mailOf(name), password: p.text);
      }
    } on AuthException catch (e) {
      err = e.message.contains('Invalid login') ? 'Wrong username or password' : e.message;
    } catch (e) {
      err = '$e';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(body: Center(child: SingleChildScrollView(child: Container(
    width: 360, margin: const EdgeInsets.all(20), padding: const EdgeInsets.all(28),
    decoration: BoxDecoration(color: side, borderRadius: BorderRadius.circular(20)),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('🎧 Hush', textAlign: TextAlign.center, style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      Text(reg ? 'Create your account' : 'Welcome back', textAlign: TextAlign.center, style: const TextStyle(color: dim)),
      const SizedBox(height: 20),
      TextField(controller: u, decoration: const InputDecoration(hintText: 'Username')),
      const SizedBox(height: 10),
      TextField(controller: p, obscureText: true, decoration: const InputDecoration(hintText: 'Password'), onSubmitted: (_) => go()),
      if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err!, style: const TextStyle(color: Colors.redAccent))),
      const SizedBox(height: 16),
      FilledButton(onPressed: busy ? null : go,
        child: Padding(padding: const EdgeInsets.all(12), child: Text(reg ? 'Create account' : 'Log in'))),
      TextButton(onPressed: () => setState(() { reg = !reg; err = null; }),
        child: Text(reg ? 'Have an account? Log in' : 'New here? Create account')),
    ])))));
}

// ---------------- Friends + chat ----------------
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomeState();
}

class _HomeState extends State<HomePage> {
  final me = sb.auth.currentUser!.id;
  String myName = '';
  List<Map<String, dynamic>> friends = [], msgs = [];
  Map<String, dynamic>? sel;
  Call? call;
  final subs = <StreamSubscription>[];
  final msgC = TextEditingController();

  @override
  void initState() { super.initState(); boot(); }

  Future<void> boot() async {
    try {
      final p = await sb.from('profiles').select('username').eq('id', me).single();
      myName = p['username'];
      final c = Call(me, myName);
      await c.init();
      c.addListener(() {
        if (!mounted) return;
        setState(() {});
        if (c.note != null) { toast(c.note!); c.note = null; }
      });
      call = c;
      subs.add(sb.from('friendships').stream(primaryKey: ['id']).listen((_) => loadFriends()));
      subs.add(sb.from('messages').stream(primaryKey: ['id']).order('created_at').limit(300)
        .listen((r) { if (mounted) setState(() => msgs = r); }));
      if (mounted) setState(() {});
    } catch (e) { toast('Could not connect: $e'); }
  }

  @override
  void dispose() { for (final s in subs) { s.cancel(); } call?.dispose(); super.dispose(); }

  void toast(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));

  Future<void> loadFriends() async {
    final r = await sb.from('friendships').select(
      'id,status,requester,addressee,r:profiles!friendships_requester_fkey(username),a:profiles!friendships_addressee_fkey(username)');
    final l = <Map<String, dynamic>>[];
    for (final f in r) {
      final out = f['requester'] == me;
      l.add({'fid': f['id'], 'id': out ? f['addressee'] : f['requester'], 'name': (out ? f['a'] : f['r'])['username'],
        'status': f['status'], 'incoming': !out});
    }
    if (mounted) setState(() => friends = l);
  }

  Future<void> addFriend() async {
    final t = TextEditingController();
    final name = await showDialog<String>(context: context, builder: (c) => AlertDialog(backgroundColor: side,
      title: const Text('Add friend'),
      content: TextField(controller: t, autofocus: true, decoration: const InputDecoration(hintText: 'Their username')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, t.text.trim().toLowerCase()), child: const Text('Send request')),
      ]));
    if (name == null || name.isEmpty) return;
    try {
      final p = await sb.from('profiles').select('id').eq('username', name).maybeSingle();
      if (p == null) return toast('No user called $name');
      if (p['id'] == me) return toast("That's you!");
      if (friends.any((f) => f['id'] == p['id'])) return toast('Already in your list');
      await sb.from('friendships').insert({'requester': me, 'addressee': p['id']});
      toast('Friend request sent to $name');
      loadFriends();
    } catch (e) { toast('Could not add: $e'); }
  }

  Future<void> send() async {
    final t = msgC.text.trim();
    if (t.isEmpty || sel == null) return;
    msgC.clear();
    try { await sb.from('messages').insert({'sender': me, 'receiver': sel!['id'], 'body': t}); }
    catch (e) { toast('Not sent: $e'); }
  }

  Widget friendTile(Map<String, dynamic> f) {
    final pending = f['status'] == 'pending';
    return ListTile(
      leading: avatar(f['name']), title: Text(f['name']),
      selected: sel?['id'] == f['id'], selectedTileColor: card,
      subtitle: pending ? Text(f['incoming'] ? 'Wants to be friends' : 'Request sent', style: const TextStyle(color: dim)) : null,
      trailing: pending && f['incoming'] ? Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(icon: const Icon(Icons.check, color: Colors.greenAccent), onPressed: () async {
          await sb.from('friendships').update({'status': 'accepted'}).eq('id', f['fid']); loadFriends(); }),
        IconButton(icon: const Icon(Icons.close, color: Colors.redAccent), onPressed: () async {
          await sb.from('friendships').delete().eq('id', f['fid']); loadFriends(); }),
      ]) : null,
      onTap: pending ? null : () => setState(() => sel = f));
  }

  Widget sidebar() => Container(color: side, child: SafeArea(child: Column(children: [
    ListTile(title: const Text('🎧 Hush', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
      trailing: IconButton(tooltip: 'Add friend', icon: const Icon(Icons.person_add_alt_1), onPressed: addFriend)),
    Expanded(child: ListView(children: [
      for (final f in friends) friendTile(f),
      if (friends.isEmpty) const Padding(padding: EdgeInsets.all(20),
        child: Text('No friends yet. Tap the + person icon to add someone by username.', style: TextStyle(color: dim))),
    ])),
    Container(color: card, child: ListTile(leading: avatar(myName), title: Text(myName),
      trailing: IconButton(tooltip: 'Log out', icon: const Icon(Icons.logout),
        onPressed: () async { await call?.end(); await sb.auth.signOut(); }))),
  ])));

  Widget chat(bool narrow) {
    final f = sel!, id = f['id'];
    final l = msgs.where((m) => (m['sender'] == id && m['receiver'] == me) || (m['sender'] == me && m['receiver'] == id)).toList();
    return SafeArea(child: Column(children: [
      Container(color: side, child: ListTile(
        leading: narrow ? IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => setState(() => sel = null)) : avatar(f['name']),
        title: Text(f['name'], style: const TextStyle(fontWeight: FontWeight.bold)),
        trailing: IconButton.filled(tooltip: 'Voice call', icon: const Icon(Icons.call), onPressed: () => call?.start(id, f['name'])))),
      Expanded(child: ListView.builder(reverse: true, padding: const EdgeInsets.all(12), itemCount: l.length, itemBuilder: (_, i) {
        final m = l[i], mine = m['sender'] == me;
        return Align(alignment: mine ? Alignment.centerRight : Alignment.centerLeft, child: Container(
          margin: const EdgeInsets.symmetric(vertical: 3), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          constraints: const BoxConstraints(maxWidth: 420),
          decoration: BoxDecoration(color: mine ? accent : card, borderRadius: BorderRadius.circular(16)),
          child: Text('${m['body'] ?? ''}')));
      })),
      Padding(padding: const EdgeInsets.all(10), child: Row(children: [
        Expanded(child: TextField(controller: msgC, decoration: InputDecoration(hintText: 'Message ${f['name']}'), onSubmitted: (_) => send())),
        const SizedBox(width: 8),
        IconButton.filled(icon: const Icon(Icons.send), onPressed: send),
      ])),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.of(context).size.width < 700;
    const empty = Center(child: Text('Pick a friend to chat or call', style: TextStyle(color: dim)));
    final body = narrow ? (sel == null ? sidebar() : chat(true))
      : Row(children: [SizedBox(width: 280, child: sidebar()), Expanded(child: sel == null ? empty : chat(false))]);
    final c = call;
    return Scaffold(body: Stack(children: [body, if (c != null && c.state != 'idle') Positioned.fill(child: CallView(c))]));
  }
}

// ---------------- Call screen ----------------
class CallView extends StatelessWidget {
  const CallView(this.c, {super.key});
  final Call c;

  Widget btn(IconData i, Color col, VoidCallback f, String tip) => Padding(padding: const EdgeInsets.all(8),
    child: IconButton.filled(tooltip: tip, iconSize: 28, onPressed: f, icon: Icon(i),
      style: IconButton.styleFrom(backgroundColor: col, foregroundColor: Colors.white, padding: const EdgeInsets.all(16))));

  Future<void> share(BuildContext ctx) async {
    if (c.sharing) return c.stopShare();
    String? src;
    if (!Platform.isAndroid) {
      final list = await desktopCapturer.getSources(types: [SourceType.Screen, SourceType.Window]);
      if (!ctx.mounted) return;
      src = await showDialog<String>(context: ctx, builder: (d) => SimpleDialog(backgroundColor: side,
        title: const Text('Share what?'), children: [
          for (final x in list) SimpleDialogOption(onPressed: () => Navigator.pop(d, x.id),
            child: Text(x.name.isEmpty ? 'Screen' : x.name, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ]));
      if (src == null) return;
    }
    await c.startShare(src);
  }

  @override
  Widget build(BuildContext context) {
    final s = c.state, n = c.peerName ?? '?';
    return Material(color: bg, child: SafeArea(child: Column(children: [
      Expanded(child: c.remoteSharing
        ? Padding(padding: const EdgeInsets.all(8), child: RTCVideoView(c.remote, objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitContain))
        : Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            avatar(n, 56), const SizedBox(height: 16),
            Text(n, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
            Text(s == 'incoming' ? 'Incoming voice call…' : s == 'outgoing' ? 'Calling…' : c.sharing ? 'You are sharing your screen' : 'In call',
              style: const TextStyle(color: dim)),
          ])),
      Wrap(alignment: WrapAlignment.center, children: s == 'incoming'
        ? [btn(Icons.call, Colors.green, c.accept, 'Accept'), btn(Icons.call_end, Colors.red, c.decline, 'Decline')]
        : [
            if (s == 'active') btn(c.muted ? Icons.mic_off : Icons.mic, card, c.toggleMute, 'Mute'),
            if (s == 'active' && Platform.isAndroid) btn(c.speaker ? Icons.volume_up : Icons.hearing, card, c.toggleSpeaker, 'Speaker'),
            if (s == 'active') btn(c.sharing ? Icons.stop_screen_share : Icons.screen_share, c.sharing ? accent : card, () => share(context), 'Share screen'),
            btn(Icons.call_end, Colors.red, c.end, 'Hang up'),
          ]),
      const SizedBox(height: 20),
    ])));
  }
}

// ---------------- WebRTC call logic (signaling over Supabase Realtime) ----------------
class Call extends ChangeNotifier {
  Call(this.me, this.myName);
  final String me, myName;
  String state = 'idle';
  String? peer, peerName, note, _iceFrom;
  RTCPeerConnection? pc;
  MediaStream? mic, screen;
  RTCRtpSender? vs;
  final remote = RTCVideoRenderer();
  bool muted = false, speaker = true, sharing = false, remoteSharing = false, remoteSet = false, _dead = false;
  final ice = <RTCIceCandidate>[];
  Map<String, dynamic>? offer;
  Timer? ring;
  final ch = <String, Future<RealtimeChannel>>{};

  void up() { if (!_dead) notifyListeners(); }
  Future<void> init() async { await remote.initialize(); await join(me); }

  Future<RealtimeChannel> join(String id) => ch[id] ??= _join(id);
  Future<RealtimeChannel> _join(String id) async {
    final done = Completer<void>();
    final c = sb.channel('inbox:$id', opts: const RealtimeChannelConfig(self: false));
    if (id == me) c.onBroadcast(event: 'sig', callback: onSig);
    c.subscribe((s, _) { if (s == RealtimeSubscribeStatus.subscribed && !done.isCompleted) done.complete(); });
    try { await done.future.timeout(const Duration(seconds: 10)); } catch (e) { ch.remove(id); rethrow; }
    return c;
  }

  Future<void> tx(String to, Map<String, dynamic> m) async {
    final c = await join(to);
    await c.sendBroadcastMessage(event: 'sig', payload: {...m, 'from': me, 'name': myName, 'to': to});
  }

  Future<void> onSig(Map<String, dynamic> raw) async {
    final m = raw['payload'] is Map ? Map<String, dynamic>.from(raw['payload']) : raw;
    final from = m['from'];
    if (from is! String || m['to'] != me) return;
    try {
      switch (m['t']) {
        case 'offer':
          if (state != 'idle') { tx(from, {'t': 'busy'}); return; }
          if (_iceFrom != from) ice.clear();
          peer = from; peerName = '${m['name']}'; offer = m; state = 'incoming'; up();
        case 'answer':
          if (from != peer || pc == null) return;
          await pc!.setRemoteDescription(RTCSessionDescription(m['sdp'], 'answer'));
          remoteSet = true; ring?.cancel(); state = 'active'; await flush(); up();
        case 'ice':
          if (peer != null && from != peer) return;
          final c = RTCIceCandidate(m['c'], m['mid'], m['idx']);
          if (pc != null && remoteSet) { await pc!.addCandidate(c); } else { _iceFrom = from; ice.add(c); }
        case 'share':
          if (from == peer) { remoteSharing = m['on'] == true; up(); }
        case 'busy' || 'decline' || 'bye':
          if (from == peer) end(tell: false, why: m['t'] == 'busy' ? '$peerName is busy' : m['t'] == 'decline' ? 'Call declined' : 'Call ended');
      }
    } catch (_) {}
  }

  Future<void> setup() async {
    if (Platform.isAndroid && !(await Permission.microphone.request()).isGranted) throw 'Microphone permission denied';
    mic = await navigator.mediaDevices.getUserMedia({
      'audio': {'echoCancellation': true, 'noiseSuppression': true, 'autoGainControl': true}, 'video': false});
    pc = await createPeerConnection({'sdpSemantics': 'unified-plan', 'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
      if (kTurn.isNotEmpty) {'urls': kTurn, 'username': kTurnU, 'credential': kTurnP},
    ]});
    for (final t in mic!.getAudioTracks()) { await pc!.addTrack(t, mic!); }
    pc!.onIceCandidate = (c) {
      final p = peer;
      if (c.candidate != null && p != null) tx(p, {'t': 'ice', 'c': c.candidate, 'mid': c.sdpMid, 'idx': c.sdpMLineIndex});
    };
    pc!.onTrack = (e) async {
      if (e.track.kind != 'video') return;
      var s = e.streams.isNotEmpty ? e.streams.first : null;
      if (s == null) { s = await createLocalMediaStream('remote'); await s.addTrack(e.track); }
      remote.srcObject = s; up();
    };
    pc!.onConnectionState = (s) { if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed) end(why: 'Connection lost'); };
    if (Platform.isAndroid) { try { await Helper.setSpeakerphoneOn(speaker); } catch (_) {} }
  }

  Future<void> start(String id, String name) async {
    if (state != 'idle') return;
    peer = id; peerName = name; state = 'outgoing'; up();
    try {
      await setup();
      final tr = await pc!.addTransceiver(kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv));
      vs = tr.sender;
      final o = await pc!.createOffer();
      await pc!.setLocalDescription(o);
      await tx(id, {'t': 'offer', 'sdp': o.sdp});
      ring = Timer(const Duration(seconds: 40), () { if (state == 'outgoing') end(why: 'No answer'); });
    } catch (e) { end(why: 'Call failed: $e'); }
  }

  Future<void> accept() async {
    final m = offer;
    if (m == null) return;
    state = 'active'; up();
    try {
      await setup();
      await pc!.setRemoteDescription(RTCSessionDescription(m['sdp'], 'offer'));
      remoteSet = true;
      for (final t in await pc!.getTransceivers()) {
        if (t.receiver.track?.kind == 'video') { await t.setDirection(TransceiverDirection.SendRecv); vs = t.sender; }
      }
      final a = await pc!.createAnswer();
      await pc!.setLocalDescription(a);
      await tx(peer!, {'t': 'answer', 'sdp': a.sdp});
      await flush();
    } catch (e) { end(why: 'Call failed: $e'); }
  }

  void decline() { final p = peer; if (p != null) tx(p, {'t': 'decline'}); end(tell: false); }
  Future<void> flush() async { for (final c in List.of(ice)) { await pc?.addCandidate(c); } ice.clear(); }
  void toggleMute() { muted = !muted; mic?.getAudioTracks().forEach((t) => t.enabled = !muted); up(); }
  Future<void> toggleSpeaker() async { speaker = !speaker; try { await Helper.setSpeakerphoneOn(speaker); } catch (_) {} up(); }

  Future<void> startShare(String? src) async {
    if (vs == null || peer == null) { note = 'Screen share not ready'; up(); return; }
    try {
      if (Platform.isAndroid) {
        await FlutterBackground.initialize(androidConfig: const FlutterBackgroundAndroidConfig(
          notificationTitle: 'Hush', notificationText: 'Sharing your screen'));
        await FlutterBackground.enableBackgroundExecution();
        screen = await navigator.mediaDevices.getDisplayMedia({'video': true, 'audio': false});
      } else {
        screen = await navigator.mediaDevices.getDisplayMedia({'video': {'deviceId': {'exact': src}, 'mandatory': {'frameRate': 15.0}}});
      }
      final t = screen!.getVideoTracks().first;
      t.onEnded = stopShare;
      await vs!.replaceTrack(t);
      sharing = true; up();
      tx(peer!, {'t': 'share', 'on': true});
    } catch (e) { note = 'Screen share failed: $e'; await stopShare(); }
  }

  Future<void> stopShare() async {
    try { await vs?.replaceTrack(null); } catch (_) {}
    screen?.getTracks().forEach((t) => t.stop());
    await screen?.dispose(); screen = null;
    if (Platform.isAndroid && FlutterBackground.isBackgroundExecutionEnabled) {
      try { await FlutterBackground.disableBackgroundExecution(); } catch (_) {}
    }
    if (sharing && peer != null) tx(peer!, {'t': 'share', 'on': false});
    sharing = false; up();
  }

  Future<void> end({bool tell = true, String? why}) async {
    if (state == 'idle') return;
    final p = peer;
    ring?.cancel();
    if (tell && p != null) tx(p, {'t': 'bye'});
    state = 'idle'; up();
    await stopShare();
    mic?.getTracks().forEach((t) => t.stop());
    await mic?.dispose(); mic = null;
    await pc?.close(); pc = null; vs = null; remote.srcObject = null;
    peer = null; peerName = null; offer = null; ice.clear();
    remoteSet = false; remoteSharing = false; muted = false;
    note = why; up();
  }

  @override
  void dispose() {
    end();
    _dead = true;
    for (final f in ch.values) { f.then((c) => sb.removeChannel(c)).ignore(); }
    remote.dispose();
    super.dispose();
  }
}
