import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:qr_flutter/qr_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

void main() => runApp(const LinkinoApp());

class LinkinoApp extends StatelessWidget {
  const LinkinoApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF087E8B);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'لینکینو',
      locale: const Locale('fa'),
      supportedLocales: const [Locale('fa'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        scaffoldBackgroundColor: const Color(0xFFF5F8FA),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      home: const LinkinoHomePage(),
    );
  }
}

class LinkRecord {
  const LinkRecord({
    required this.original,
    required this.short,
    required this.createdAt,
    this.openedFromApp = 0,
  });

  final String original;
  final String short;
  final DateTime createdAt;
  final int openedFromApp;

  LinkRecord copyWith({int? openedFromApp}) => LinkRecord(
        original: original,
        short: short,
        createdAt: createdAt,
        openedFromApp: openedFromApp ?? this.openedFromApp,
      );

  Map<String, dynamic> toJson() => {
        'original': original,
        'short': short,
        'createdAt': createdAt.toIso8601String(),
        'openedFromApp': openedFromApp,
      };

  factory LinkRecord.fromJson(Map<String, dynamic> json) => LinkRecord(
        original: json['original'] as String,
        short: json['short'] as String,
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
            DateTime.now(),
        openedFromApp: (json['openedFromApp'] as num?)?.toInt() ?? 0,
      );
}

class LinkinoHomePage extends StatefulWidget {
  const LinkinoHomePage({super.key});

  @override
  State<LinkinoHomePage> createState() => _LinkinoHomePageState();
}

class _LinkinoHomePageState extends State<LinkinoHomePage> {
  final _urlController = TextEditingController();
  final List<LinkRecord> _links = [];
  bool _loading = false;
  String? _error;
  LinkRecord? _selected;

  @override
  void initState() {
    super.initState();
    _loadLinks();
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _loadLinks() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('linkino.links');
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      if (!mounted) return;
      setState(() {
        _links
          ..clear()
          ..addAll(decoded.map((item) =>
              LinkRecord.fromJson(item as Map<String, dynamic>)));
        if (_links.isNotEmpty) _selected = _links.first;
      });
    } catch (_) {
      // Ignore damaged local history and keep the app usable.
    }
  }

  Future<void> _saveLinks() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'linkino.links',
      jsonEncode(_links.map((link) => link.toJson()).toList()),
    );
  }

  String? _normalizeUrl(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    final candidate = trimmed.contains('://') ? trimmed : 'https://$trimmed';
    final uri = Uri.tryParse(candidate);
    if (uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        !uri.host.contains('.')) {
      return null;
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    return uri.toString();
  }

  Future<void> _shorten() async {
    final original = _normalizeUrl(_urlController.text);
    if (original == null) {
      setState(() => _error = 'یک آدرس اینترنتی معتبر وارد کنید.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final endpoint = Uri.https('is.gd', '/create.php', {
        'format': 'simple',
        'url': original,
      });
      final response = await http.get(endpoint).timeout(
            const Duration(seconds: 20),
          );
      if (response.statusCode != 200) {
        throw Exception('پاسخی از سرویس کوتاه‌کننده دریافت نشد.');
      }
      final shortUrl = response.body.trim();
      if (!shortUrl.startsWith('https://is.gd/') &&
          !shortUrl.startsWith('http://is.gd/')) {
        throw Exception(shortUrl.startsWith('Error:')
            ? shortUrl.replaceFirst('Error:', '').trim()
            : 'ساخت لینک کوتاه انجام نشد.');
      }
      final record = LinkRecord(
        original: original,
        short: shortUrl,
        createdAt: DateTime.now(),
      );
      setState(() {
        _links.insert(0, record);
        _selected = record;
        _urlController.clear();
      });
      await _saveLinks();
    } catch (error) {
      final message = error.toString().replaceFirst('Exception: ', '');
      setState(() => _error = message.contains('SocketException')
          ? 'اتصال اینترنت را بررسی کنید.'
          : message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('لینک کپی شد')),
    );
  }

  Future<void> _open(LinkRecord record) async {
    final uri = Uri.tryParse(record.short);
    if (uri == null) return;
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened || !mounted) return;
    final index = _links.indexOf(record);
    if (index < 0) return;
    setState(() {
      final updated = _links[index].copyWith(
        openedFromApp: _links[index].openedFromApp + 1,
      );
      _links[index] = updated;
      if (_selected?.short == updated.short) _selected = updated;
    });
    await _saveLinks();
  }

  Future<void> _delete(LinkRecord record) async {
    setState(() {
      _links.removeWhere((item) => item.short == record.short);
      if (_selected?.short == record.short) {
        _selected = _links.isEmpty ? null : _links.first;
      }
    });
    await _saveLinks();
  }

  String _shortHost(String value) => Uri.tryParse(value)?.host ?? value;

  @override
  Widget build(BuildContext context) {
    final totalOpens =
        _links.fold<int>(0, (sum, item) => sum + item.openedFromApp);
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Row(
            children: [
              Icon(Icons.link_rounded, color: Color(0xFF087E8B)),
              SizedBox(width: 8),
              Text('لینکینو', style: TextStyle(fontWeight: FontWeight.w800)),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'پاک کردن تاریخچه',
              onPressed: _links.isEmpty
                  ? null
                  : () async {
                      setState(() {
                        _links.clear();
                        _selected = null;
                      });
                      await _saveLinks();
                    },
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
            children: [
              _heroCard(),
              const SizedBox(height: 18),
              _stats(totalOpens),
              const SizedBox(height: 22),
              const Text(
                'کوتاه‌کردن لینک جدید',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _urlController,
                keyboardType: TextInputType.url,
                textDirection: TextDirection.ltr,
                textAlign: TextAlign.left,
                decoration: const InputDecoration(
                  hintText: 'https://example.com/your-long-link',
                  prefixIcon: Icon(Icons.public),
                ),
                onSubmitted: (_) {
                  if (!_loading) _shorten();
                },
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 52,
                child: FilledButton.icon(
                  onPressed: _loading ? null : _shorten,
                  icon: _loading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.auto_awesome),
                  label: Text(_loading ? 'در حال ساخت لینک...' : 'کوتاه کن'),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(color: Colors.red)),
              ],
              if (_selected != null) ...[
                const SizedBox(height: 22),
                _selectedCard(_selected!),
              ],
              const SizedBox(height: 24),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'تاریخچه لینک‌ها',
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                    ),
                  ),
                  Text('${_links.length} لینک',
                      style: TextStyle(color: Colors.grey.shade600)),
                ],
              ),
              const SizedBox(height: 10),
              if (_links.isEmpty)
                _emptyState()
              else
                ..._links.map(_historyTile),
              const SizedBox(height: 20),
              Text(
                'کوتاه‌سازی با سرویس is.gd انجام می‌شود. آمار بازشدن، فقط دفعاتی را می‌شمارد که لینک از داخل همین برنامه باز شده باشد؛ این عدد آمار کل بازدیدهای لینک نیست.',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 11, height: 1.7),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _heroCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF075B66), Color(0xFF0B9AA5)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.link_rounded, color: Colors.white, size: 34),
          SizedBox(height: 14),
          Text(
            'لینک‌های بلند، کوتاه و مرتب',
            style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 7),
          Text(
            'لینک بساز، QR Code دریافت کن و تاریخچه لینک‌هایت را نگه دار.',
            style: TextStyle(color: Colors.white, height: 1.7),
          ),
        ],
      ),
    );
  }

  Widget _stats(int totalOpens) {
    return Row(
      children: [
        Expanded(
          child: _statCard(
            icon: Icons.link,
            label: 'لینک‌های ساخته‌شده',
            value: _links.length.toString(),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _statCard(
            icon: Icons.open_in_new,
            label: 'بازکردن از برنامه',
            value: totalOpens.toString(),
          ),
        ),
      ],
    );
  }

  Widget _statCard({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: const Color(0xFF087E8B)),
          const SizedBox(height: 10),
          Text(value, style: const TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
          Text(label, style: TextStyle(fontSize: 11, color: Colors.grey.shade600)),
        ],
      ),
    );
  }

  Widget _selectedCard(LinkRecord record) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFB8E2E4)),
      ),
      child: Column(
        children: [
          const Row(
            children: [
              Icon(Icons.check_circle, color: Color(0xFF087E8B)),
              SizedBox(width: 8),
              Text('لینک کوتاه شما آماده است', style: TextStyle(fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 14),
          SelectableText(
            record.short,
            textDirection: TextDirection.ltr,
            style: const TextStyle(color: Color(0xFF087E8B), fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          QrImageView(
            data: record.short,
            version: QrVersions.auto,
            size: 172,
            backgroundColor: Colors.white,
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: () => _copy(record.short),
                icon: const Icon(Icons.copy),
                label: const Text('کپی لینک'),
              ),
              FilledButton.tonalIcon(
                onPressed: () => _open(record),
                icon: const Icon(Icons.open_in_new),
                label: const Text('بازکردن'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _historyTile(LinkRecord record) {
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 9),
      child: ListTile(
        onTap: () => setState(() => _selected = record),
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFE0F2F1),
          child: Icon(Icons.link, color: Color(0xFF087E8B)),
        ),
        title: Text(
          _shortHost(record.short),
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.right,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          record.original,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: TextDirection.ltr,
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'copy') _copy(record.short);
            if (value == 'delete') _delete(record);
            if (value == 'open') _open(record);
          },
          itemBuilder: (context) => const [
            PopupMenuItem(value: 'copy', child: Text('کپی لینک')),
            PopupMenuItem(value: 'open', child: Text('بازکردن لینک')),
            PopupMenuItem(value: 'delete', child: Text('حذف')),
          ],
        ),
      ),
    );
  }

  Widget _emptyState() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
      child: Column(
        children: [
          Icon(Icons.link_off, size: 36, color: Colors.grey.shade400),
          const SizedBox(height: 8),
          const Text('هنوز لینکی نساخته‌اید'),
          const SizedBox(height: 4),
          Text(
            'آدرس موردنظرتان را وارد کنید تا لینک کوتاه و QR آن ساخته شود.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
