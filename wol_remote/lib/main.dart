import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(const WolApp());
}

class WolProfile {
  String id;
  String name;
  String mac;
  String lanIp;
  String broadcastIp;
  int lanPort;
  String wanHost;
  int wanPort;
  int wanStatusPort;
  String rustdeskId;
  int agentPort;
  String agentToken;

  WolProfile({
    required this.id,
    required this.name,
    required this.mac,
    required this.lanIp,
    required this.broadcastIp,
    required this.lanPort,
    required this.wanHost,
    required this.wanPort,
    required this.wanStatusPort,
    required this.rustdeskId,
    required this.agentPort,
    required this.agentToken,
  });

  factory WolProfile.fromJson(Map<String, dynamic> json) {
    final name = json['name']?.toString() ?? 'PC';
    final savedRdId = json['rustdeskId']?.toString() ?? '';
    final savedToken = json['agentToken']?.toString() ?? '';
    return WolProfile(
      id: json['id']?.toString() ?? DateTime.now().millisecondsSinceEpoch.toString(),
      name: name,
      mac: json['mac']?.toString() ?? '',
      lanIp: json['lanIp']?.toString() ?? '192.168.1.11',
      broadcastIp: json['broadcastIp']?.toString() ?? '192.168.1.255',
      lanPort: (json['lanPort'] as num?)?.toInt() ?? 9,
      wanHost: json['wanHost']?.toString() ?? '',
      wanPort: (json['wanPort'] as num?)?.toInt() ?? 9999,
      wanStatusPort: (json['wanStatusPort'] as num?)?.toInt() ?? 0,
      rustdeskId: savedRdId.isNotEmpty
          ? savedRdId
          : (name == 'COMPUTER-V' ? '1752894957' : ''),
      agentPort: (json['agentPort'] as num?)?.toInt() ?? 9997,
      agentToken: savedToken.isNotEmpty
          ? savedToken
          : (name == 'COMPUTER-V' ? 'CHANGE_ME_SECRET_TOKEN' : ''),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'mac': mac,
        'lanIp': lanIp,
        'broadcastIp': broadcastIp,
        'lanPort': lanPort,
        'wanHost': wanHost,
        'wanPort': wanPort,
        'wanStatusPort': wanStatusPort,
        'rustdeskId': rustdeskId,
        'agentPort': agentPort,
        'agentToken': agentToken,
      };
}

class WolApp extends StatelessWidget {
  const WolApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PC Remote Wake',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0B0F17),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF00E5A3),
          secondary: Color(0xFF3B82F6),
          surface: Color(0xFF131A26),
        ),
        useMaterial3: true,
      ),
      home: const WolDashboardPage(),
    );
  }
}

class WolDashboardPage extends StatefulWidget {
  const WolDashboardPage({super.key});

  @override
  State<WolDashboardPage> createState() => _WolDashboardPageState();
}

class _WolDashboardPageState extends State<WolDashboardPage> {
  static const _channel = MethodChannel('com.darktutemi.wol_remote/wol');

  List<WolProfile> _profiles = [];
  int _selectedIndex = 0;

  bool _isCheckingStatus = false;
  bool? _isOnline;
  String _statusDetail = 'Đang kiểm tra...';
  int _latencyMs = -1;

  int? _gpuTemp;
  int? _gpuLoad;
  int? _cpuTemp;
  int? _cpuLoad;
  int? _ramPercent;

  bool _isSending = false;
  bool _isWaitingBoot = false;
  Timer? _bootPollTimer;
  int _bootPollCount = 0;

  final List<_LogEntry> _logs = [];

  WolProfile? get _activeProfile =>
      _profiles.isEmpty ? null : _profiles[_selectedIndex.clamp(0, _profiles.length - 1)];

  @override
  void initState() {
    super.initState();
    _initProfiles();
  }

  @override
  void dispose() {
    _bootPollTimer?.cancel();
    super.dispose();
  }

  Future<void> _initProfiles() async {
    try {
      final raw = await _channel.invokeMethod<String>('loadProfiles');
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw) as List<dynamic>;
        if (decoded.isNotEmpty) {
          setState(() {
            _profiles = decoded
                .map((e) => WolProfile.fromJson(Map<String, dynamic>.from(e as Map)))
                .toList();
          });
          _checkStatus();
          return;
        }
      }
    } catch (_) {}

    setState(() {
      _profiles = [
        WolProfile(
          id: 'default-computer-v',
          name: 'COMPUTER-V',
          mac: '74:56:3C:38:D5:38',
          lanIp: '192.168.1.11',
          broadcastIp: '192.168.1.255',
          lanPort: 9,
          wanHost: 'YOUR_PUBLIC_IP',
          wanPort: 9999,
          wanStatusPort: 9998,
          rustdeskId: '1752894957',
          agentPort: 9997,
          agentToken: 'CHANGE_ME_SECRET_TOKEN',
        ),
      ];
    });
    await _saveProfiles();
    _checkStatus();
  }

  Future<void> _saveProfiles() async {
    try {
      final json = jsonEncode(_profiles.map((p) => p.toJson()).toList());
      await _channel.invokeMethod('saveProfiles', {'json': json});
    } catch (e) {
      _addLog('Không lưu được profile: $e', isError: true);
    }
  }

  void _addLog(String message, {bool isError = false}) {
    final now = DateTime.now();
    final ts =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    setState(() {
      _logs.insert(0, _LogEntry(time: ts, message: message, isError: isError));
      if (_logs.length > 30) {
        _logs.removeLast();
      }
    });
  }

  Future<void> _checkStatus({bool silent = false}) async {
    final p = _activeProfile;
    if (p == null || _isCheckingStatus) return;

    if (!silent) {
      setState(() {
        _isCheckingStatus = true;
        _statusDetail = 'Đang quét trạng thái...';
      });
    }

    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('checkHostStatus', {
        'lanIp': p.lanIp,
        'wanHost': p.wanHost,
        'wanStatusPort': p.wanStatusPort,
      });

      final online = res?['online'] == true;
      final mode = res?['mode']?.toString() ?? '';
      final latency = (res?['latencyMs'] as num?)?.toInt() ?? -1;

      if (!mounted) return;
      setState(() {
        _isCheckingStatus = false;
        _isOnline = online;
        _latencyMs = latency;
        if (online) {
          _isWaitingBoot = false;
          _bootPollTimer?.cancel();
          _statusDetail = mode == 'LAN'
              ? 'Đang hoạt động (Wi-Fi LAN • ${latency}ms)'
              : 'Đang hoạt động (4G/WAN • ${latency}ms)';
        } else {
          _gpuTemp = null;
          _gpuLoad = null;
          _cpuTemp = null;
          _cpuLoad = null;
          _ramPercent = null;
          _statusDetail = _isWaitingBoot
              ? 'Đang chờ máy tính khởi động...'
              : (p.wanStatusPort > 0
                  ? 'Đang tắt / Không phản hồi'
                  : 'Offline trên LAN (chưa mở port check 4G)');
        }
      });
      if (online) {
        _fetchHardwareStats();
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isCheckingStatus = false;
        _isOnline = false;
        _statusDetail = 'Lỗi kiểm tra: $e';
      });
    }
  }

  Future<void> _fetchHardwareStats() async {
    final p = _activeProfile;
    if (p == null || p.agentToken.trim().isEmpty) return;
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('sendPowerCommand', {
        'lanIp': p.lanIp,
        'wanHost': p.wanHost,
        'agentPort': p.agentPort,
        'cmd': 'stats',
        'token': p.agentToken,
      });
      final rawResp = res?['response']?.toString() ?? '{}';
      final decoded = jsonDecode(rawResp) as Map<String, dynamic>;
      if (decoded['ok'] == true && mounted) {
        setState(() {
          final gt = (decoded['gpuTemp'] as num?)?.toInt() ?? -1;
          final gl = (decoded['gpuLoad'] as num?)?.toInt() ?? -1;
          final ct = (decoded['cpuTemp'] as num?)?.toInt() ?? -1;
          final cl = (decoded['cpuLoad'] as num?)?.toInt() ?? -1;
          final rp = (decoded['ramPercent'] as num?)?.toInt() ?? -1;
          _gpuTemp = gt >= 0 ? gt : null;
          _gpuLoad = gl >= 0 ? gl : null;
          _cpuTemp = ct >= 0 ? ct : null;
          _cpuLoad = cl >= 0 ? cl : null;
          _ramPercent = rp >= 0 ? rp : null;
        });
      }
    } catch (_) {}
  }

  Uint8List _buildMagicPacket(String macInput) {
    final cleaned = macInput.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '');
    if (cleaned.length != 12) {
      throw const FormatException('Địa chỉ MAC không hợp lệ (cần đúng 12 ký tự hex).');
    }
    final macBytes = Uint8List(6);
    for (int i = 0; i < 6; i++) {
      macBytes[i] = int.parse(cleaned.substring(i * 2, i * 2 + 2), radix: 16);
    }
    final packet = Uint8List(102);
    for (int i = 0; i < 6; i++) {
      packet[i] = 0xFF;
    }
    for (int i = 1; i <= 16; i++) {
      packet.setRange(i * 6, (i + 1) * 6, macBytes);
    }
    return packet;
  }

  Future<void> _sendUdp({
    required Uint8List packet,
    required String host,
    required int port,
    required bool broadcast,
    required String label,
  }) async {
    final trimmedHost = host.trim();
    if (trimmedHost.isEmpty) return;

    try {
      final target = await _channel.invokeMethod<String>('sendMagicPacket', {
        'host': trimmedHost,
        'port': port,
        'broadcast': broadcast,
        'packet': packet,
      });
      _addLog('[$label] Đã gửi 102 bytes (x3) -> $target');
    } on PlatformException catch (e) {
      _addLog('[$label] Thất bại ($trimmedHost:$port): ${e.message ?? e.code}', isError: true);
    }
  }

  Future<void> _wakePc({required bool sendLan, required bool sendWan}) async {
    final p = _activeProfile;
    if (p == null || _isSending) return;

    setState(() => _isSending = true);
    try {
      final packet = _buildMagicPacket(p.mac);

      if (sendLan && p.broadcastIp.trim().isNotEmpty) {
        await _sendUdp(
          packet: packet,
          host: p.broadcastIp,
          port: p.lanPort,
          broadcast: true,
          label: 'Wi-Fi',
        );
      }
      if (sendWan && p.wanHost.trim().isNotEmpty) {
        await _sendUdp(
          packet: packet,
          host: p.wanHost,
          port: p.wanPort,
          broadcast: false,
          label: '4G/5G',
        );
      }

      _startBootMonitor();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: const Color(0xFF1A2436),
            content: Text(
              'Đã gửi lệnh bật máy ${p.name}! Đang theo dõi trạng thái...',
              style: const TextStyle(color: Colors.white),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      _addLog('Lỗi tạo gói tin: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  void _startBootMonitor() {
    _bootPollTimer?.cancel();
    _bootPollCount = 0;
    setState(() {
      _isWaitingBoot = true;
      _statusDetail = 'Đang chờ máy tính khởi động...';
    });

    _bootPollTimer = Timer.periodic(const Duration(seconds: 3), (timer) {
      _bootPollCount++;
      if (_bootPollCount > 15 || (_isOnline == true)) {
        timer.cancel();
        if (mounted && _isOnline != true) {
          setState(() {
            _isWaitingBoot = false;
            _statusDetail = 'Đã hết thời gian chờ phản hồi';
          });
        }
        return;
      }
      _checkStatus(silent: true);
    });
  }

  Future<void> _openRustDesk() async {
    final p = _activeProfile;
    try {
      await _channel.invokeMethod('openRustDesk', {
        'rustdeskId': p?.rustdeskId ?? '',
      });
    } on PlatformException catch (e) {
      _addLog('Không mở được RustDesk: ${e.message ?? e.code}', isError: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message ?? 'Chưa cài đặt app RustDesk trên điện thoại')),
        );
      }
    }
  }

  Future<void> _confirmAndSendPowerCommand(String cmd) async {
    final p = _activeProfile;
    if (p == null || _isSending) return;

    final isRestart = cmd == 'restart';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF131A26),
        title: Text(isRestart ? 'Khởi động lại ${p.name}?' : 'Tắt máy ${p.name}?'),
        content: Text(
          isRestart
              ? 'Máy tính sẽ đóng toàn bộ ứng dụng và khởi động lại ngay sau 2 giây.'
              : 'Máy tính sẽ tắt nguồn sau 2 giây.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: isRestart ? const Color(0xFFF59E0B) : const Color(0xFFEF4444),
              foregroundColor: Colors.black,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isRestart ? 'Restart ngay' : 'Tắt máy ngay'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    setState(() => _isSending = true);

    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('sendPowerCommand', {
        'lanIp': p.lanIp,
        'wanHost': p.wanHost,
        'agentPort': p.agentPort,
        'cmd': cmd,
        'token': p.agentToken,
      });

      final host = res?['host']?.toString() ?? '';
      final rawResp = res?['response']?.toString() ?? '{}';
      final decoded = jsonDecode(rawResp) as Map<String, dynamic>;
      final ok = decoded['ok'] == true;
      final msg = decoded['msg']?.toString() ?? rawResp;

      _addLog('[PowerAgent -> $host] $msg', isError: !ok);

      if (ok && isRestart) {
        Future.delayed(const Duration(seconds: 6), () {
          if (mounted) _startBootMonitor();
        });
      } else if (ok && !isRestart) {
        setState(() {
          _isOnline = false;
          _statusDetail = 'Đã gửi lệnh tắt máy';
        });
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg)),
        );
      }
    } on PlatformException catch (e) {
      _addLog('[PowerAgent] Lỗi: ${e.message ?? e.code}', isError: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không kết nối được Agent: ${e.message ?? e.code}')),
        );
      }
    } catch (e) {
      _addLog('[PowerAgent] Lỗi: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _openProfileEditor({WolProfile? existing, int? index}) async {
    final isNew = existing == null;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final macCtrl = TextEditingController(text: existing?.mac ?? '');
    final lanIpCtrl = TextEditingController(text: existing?.lanIp ?? '192.168.1.11');
    final bcastCtrl = TextEditingController(text: existing?.broadcastIp ?? '192.168.1.255');
    final lanPortCtrl = TextEditingController(text: (existing?.lanPort ?? 9).toString());
    final wanHostCtrl = TextEditingController(text: existing?.wanHost ?? '');
    final wanPortCtrl = TextEditingController(text: (existing?.wanPort ?? 9999).toString());
    final wanStatusPortCtrl =
        TextEditingController(text: (existing?.wanStatusPort ?? 9998).toString());
    final rustdeskIdCtrl = TextEditingController(text: existing?.rustdeskId ?? '');
    final agentPortCtrl = TextEditingController(text: (existing?.agentPort ?? 9997).toString());
    final agentTokenCtrl =
        TextEditingController(text: existing?.agentToken ?? 'CHANGE_ME_SECRET_TOKEN');

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF131A26),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 20,
          bottom: MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    isNew ? 'Thêm Profile Máy Mới' : 'Chỉnh sửa Profile',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  if (!isNew && _profiles.length > 1)
                    IconButton(
                      icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                      onPressed: () {
                        setState(() {
                          _profiles.removeAt(index!);
                          if (_selectedIndex >= _profiles.length) {
                            _selectedIndex = _profiles.length - 1;
                          }
                        });
                        _saveProfiles();
                        Navigator.pop(ctx, false);
                        _checkStatus();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 14),
              _buildField(nameCtrl, 'Tên máy (VD: COMPUTER-V)', Icons.computer),
              const SizedBox(height: 10),
              _buildField(macCtrl, 'Địa chỉ MAC (VD: 74:56:3C:38:D5:38)', Icons.memory),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: _buildField(lanIpCtrl, 'IP nội bộ (Check Online)', Icons.lan),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildField(lanPortCtrl, 'Port LAN', Icons.numbers, isNumber: true),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _buildField(bcastCtrl, 'IP Broadcast Wi-Fi (VD: 192.168.1.255)', Icons.wifi),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: _buildField(wanHostCtrl, 'IP Public / DDNS (4G/5G)', Icons.public),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildField(wanPortCtrl, 'Port 4G', Icons.numbers, isNumber: true),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _buildField(
                wanStatusPortCtrl,
                'Port TCP kiểm tra Online qua 4G (0 = tắt)',
                Icons.radar,
                isNumber: true,
              ),
              const SizedBox(height: 10),
              _buildField(
                rustdeskIdCtrl,
                'RustDesk ID (VD: 1752894957)',
                Icons.cast_connected,
                isNumber: true,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _buildField(
                      agentPortCtrl,
                      'Port Restart',
                      Icons.restart_alt,
                      isNumber: true,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: _buildField(
                      agentTokenCtrl,
                      'Mã bảo mật (Token)',
                      Icons.vpn_key,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    if (nameCtrl.text.trim().isEmpty || macCtrl.text.trim().isEmpty) return;
                    final profile = WolProfile(
                      id: existing?.id ?? DateTime.now().millisecondsSinceEpoch.toString(),
                      name: nameCtrl.text.trim(),
                      mac: macCtrl.text.trim().toUpperCase(),
                      lanIp: lanIpCtrl.text.trim(),
                      broadcastIp: bcastCtrl.text.trim(),
                      lanPort: int.tryParse(lanPortCtrl.text.trim()) ?? 9,
                      wanHost: wanHostCtrl.text.trim(),
                      wanPort: int.tryParse(wanPortCtrl.text.trim()) ?? 9999,
                      wanStatusPort: int.tryParse(wanStatusPortCtrl.text.trim()) ?? 0,
                      rustdeskId: rustdeskIdCtrl.text.trim(),
                      agentPort: int.tryParse(agentPortCtrl.text.trim()) ?? 9997,
                      agentToken: agentTokenCtrl.text.trim(),
                    );
                    setState(() {
                      if (isNew) {
                        _profiles.add(profile);
                        _selectedIndex = _profiles.length - 1;
                      } else {
                        _profiles[index!] = profile;
                      }
                    });
                    Navigator.pop(ctx, true);
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Text('LƯU PROFILE', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (saved == true) {
      await _saveProfiles();
      _checkStatus();
    }
  }

  Widget _buildField(
    TextEditingController ctrl,
    String label,
    IconData icon, {
    bool isNumber = false,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: isNumber ? TextInputType.number : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, size: 20),
        filled: true,
        fillColor: const Color(0xFF0B0F17),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Colors.white12),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final profile = _activeProfile;
    final statusColor = _isOnline == true
        ? const Color(0xFF00E5A3)
        : (_isWaitingBoot ? const Color(0xFFF59E0B) : const Color(0xFFEF4444));

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Top bar + Profile Selector
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  const Icon(Icons.desktop_windows_rounded, color: Color(0xFF00E5A3), size: 26),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'PC Remote Wake',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                  ),
                  IconButton.filledTonal(
                    onPressed: () => _openProfileEditor(),
                    icon: const Icon(Icons.add),
                    tooltip: 'Thêm Profile mới',
                  ),
                ],
              ),
            ),

            // Profile chips
            if (_profiles.isNotEmpty)
              SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: _profiles.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, idx) {
                    final item = _profiles[idx];
                    final selected = idx == _selectedIndex;
                    return ChoiceChip(
                      label: Text(item.name),
                      selected: selected,
                      selectedColor: const Color(0xFF00E5A3).withOpacity(0.22),
                      side: BorderSide(
                        color: selected ? const Color(0xFF00E5A3) : Colors.white12,
                      ),
                      onSelected: (_) {
                        setState(() {
                          _selectedIndex = idx;
                          _isOnline = null;
                          _isWaitingBoot = false;
                        });
                        _bootPollTimer?.cancel();
                        _checkStatus();
                      },
                    );
                  },
                ),
              ),

            const SizedBox(height: 12),

            // Main scrollable body
            Expanded(
              child: profile == null
                  ? const Center(child: CircularProgressIndicator())
                  : ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      children: [
                        // Status & Profile Card
                        Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF162032), Color(0xFF101724)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: statusColor.withOpacity(0.35)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      color: statusColor,
                                      shape: BoxShape.circle,
                                      boxShadow: [
                                        BoxShadow(
                                          color: statusColor.withOpacity(0.6),
                                          blurRadius: 8,
                                          spreadRadius: 2,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      profile.name,
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    icon: _isCheckingStatus
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(strokeWidth: 2),
                                          )
                                        : const Icon(Icons.refresh, size: 22),
                                    onPressed: () => _checkStatus(),
                                    tooltip: 'Kiểm tra lại trạng thái',
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.tune, size: 22),
                                    onPressed: () => _openProfileEditor(
                                      existing: profile,
                                      index: _selectedIndex,
                                    ),
                                    tooltip: 'Sửa Profile',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _statusDetail,
                                style: TextStyle(
                                  color: statusColor,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                              const Divider(height: 24, color: Colors.white10),
                              _infoRow('MAC', profile.mac),
                              const SizedBox(height: 6),
                              _infoRow(
                                'Wi-Fi (LAN)',
                                '${profile.broadcastIp}:${profile.lanPort}  (Check: ${profile.lanIp})',
                              ),
                              const SizedBox(height: 6),
                              _infoRow(
                                '4G/5G (WAN)',
                                '${profile.wanHost}:${profile.wanPort}'
                                '${profile.wanStatusPort > 0 ? '  (Check: ${profile.wanStatusPort})' : ''}',
                              ),
                              if (profile.rustdeskId.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                _infoRow('RustDesk ID', profile.rustdeskId),
                              ],
                              if (_isOnline == true &&
                                  (_gpuTemp != null ||
                                      _cpuTemp != null ||
                                      _cpuLoad != null ||
                                      _ramPercent != null)) ...[
                                const Divider(height: 20, color: Colors.white10),
                                Row(
                                  children: [
                                    if (_gpuTemp != null)
                                      Expanded(
                                        child: _telemetryBadge(
                                          icon: Icons.thermostat_rounded,
                                          label: 'GPU',
                                          value:
                                              '$_gpuTemp°C${_gpuLoad != null ? ' • $_gpuLoad%' : ''}',
                                          color: _tempColor(_gpuTemp!),
                                        ),
                                      ),
                                    if (_cpuTemp != null || _cpuLoad != null) ...[
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: _telemetryBadge(
                                          icon: Icons.memory_rounded,
                                          label: 'CPU',
                                          value: _cpuTemp != null
                                              ? '$_cpuTemp°C${_cpuLoad != null ? ' • $_cpuLoad%' : ''}'
                                              : '$_cpuLoad%',
                                          color: _cpuTemp != null
                                              ? _tempColor(_cpuTemp!)
                                              : const Color(0xFFA78BFA),
                                        ),
                                      ),
                                    ],
                                    if (_ramPercent != null) ...[
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: _telemetryBadge(
                                          icon: Icons.sd_storage_rounded,
                                          label: 'RAM',
                                          value: '$_ramPercent%',
                                          color: const Color(0xFF38BDF8),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),

                        const SizedBox(height: 22),

                        // Hero Power Button
                        Center(
                          child: GestureDetector(
                            onTap: _isSending
                                ? null
                                : () => _wakePc(sendLan: true, sendWan: true),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 250),
                              width: 156,
                              height: 156,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  colors: _isOnline == true
                                      ? [const Color(0xFF00E5A3), const Color(0xFF059669)]
                                      : [const Color(0xFF2563EB), const Color(0xFF00C2FF)],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: (_isOnline == true
                                            ? const Color(0xFF00E5A3)
                                            : const Color(0xFF2563EB))
                                        .withOpacity(0.45),
                                    blurRadius: 28,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  if (_isSending)
                                    const CircularProgressIndicator(color: Colors.white)
                                  else
                                    const Icon(
                                      Icons.power_settings_new_rounded,
                                      size: 54,
                                      color: Colors.white,
                                    ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _isOnline == true ? 'ĐANG BẬT' : 'BẬT MÁY',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      letterSpacing: 1,
                                    ),
                                  ),
                                  const Text(
                                    'Wi-Fi + 4G/5G',
                                    style: TextStyle(color: Colors.white70, fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),

                        const SizedBox(height: 18),

                        // Secondary manual triggers
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _isSending
                                    ? null
                                    : () => _wakePc(sendLan: true, sendWan: false),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  side: const BorderSide(color: Colors.white12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                icon: const Icon(Icons.wifi, size: 18),
                                label: const Text('Chỉ Wi-Fi nhà'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _isSending
                                    ? null
                                    : () => _wakePc(sendLan: false, sendWan: true),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  side: const BorderSide(color: Colors.white12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                icon: const Icon(Icons.cell_tower, size: 18),
                                label: const Text('Chỉ 4G/5G'),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 12),

                        // Open RustDesk direct button
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.tonalIcon(
                            onPressed: _openRustDesk,
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              backgroundColor: _isOnline == true
                                  ? const Color(0xFF00E5A3).withOpacity(0.18)
                                  : const Color(0xFF1A2436),
                              foregroundColor: _isOnline == true
                                  ? const Color(0xFF00E5A3)
                                  : Colors.white,
                              side: BorderSide(
                                color: _isOnline == true
                                    ? const Color(0xFF00E5A3)
                                    : Colors.white12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: const Icon(Icons.cast_connected_rounded),
                            label: Text(
                              profile.rustdeskId.isNotEmpty
                                  ? 'Điều khiển ngay (Mở RustDesk • ${profile.rustdeskId})'
                                  : 'Điều khiển ngay (Mở RustDesk)',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),

                        const SizedBox(height: 10),

                        // Remote Restart / Shutdown buttons
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _isSending
                                    ? null
                                    : () => _confirmAndSendPowerCommand('restart'),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  foregroundColor: const Color(0xFFF59E0B),
                                  side: BorderSide(
                                    color: const Color(0xFFF59E0B).withOpacity(0.45),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                icon: const Icon(Icons.restart_alt_rounded, size: 19),
                                label: const Text('Restart PC'),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: _isSending
                                    ? null
                                    : () => _confirmAndSendPowerCommand('shutdown'),
                                style: OutlinedButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  foregroundColor: const Color(0xFFEF4444),
                                  side: BorderSide(
                                    color: const Color(0xFFEF4444).withOpacity(0.45),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                icon: const Icon(Icons.power_off_rounded, size: 18),
                                label: const Text('Tắt máy'),
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 20),

                        // Activity Log
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Nhật ký hoạt động',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                            if (_logs.isNotEmpty)
                              TextButton(
                                onPressed: () => setState(() => _logs.clear()),
                                child: const Text('Xóa log', style: TextStyle(fontSize: 12)),
                              ),
                          ],
                        ),
                        Container(
                          height: 140,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0E141F),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.white10),
                          ),
                          child: _logs.isEmpty
                              ? const Center(
                                  child: Text(
                                    'Chưa có lệnh nào được gửi.',
                                    style: TextStyle(color: Colors.white38, fontSize: 13),
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: _logs.length,
                                  itemBuilder: (context, index) {
                                    final log = _logs[index];
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 4),
                                      child: Text(
                                        '[${log.time}] ${log.message}',
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 11.5,
                                          color: log.isError
                                              ? Colors.redAccent
                                              : const Color(0xFF94A3B8),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Color _tempColor(int temp) {
    if (temp >= 80) return const Color(0xFFEF4444);
    if (temp >= 65) return const Color(0xFFF59E0B);
    return const Color(0xFF00E5A3);
  }

  Widget _telemetryBadge({
    required IconData icon,
    required String label,
    required String value,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withOpacity(0.3)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '$label: $value',
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(String label, String value) {
    return Row(
      children: [
        SizedBox(
          width: 96,
          child: Text(label, style: const TextStyle(color: Colors.white54, fontSize: 12.5)),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontFamily: 'monospace',
              fontSize: 12.5,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _LogEntry {
  final String time;
  final String message;
  final bool isError;
  _LogEntry({required this.time, required this.message, required this.isError});
}
