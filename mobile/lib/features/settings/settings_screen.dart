import 'package:flutter/material.dart';
import '../../core/settings.dart';

class SettingsScreen extends StatefulWidget {
  final Settings settings;
  const SettingsScreen({super.key, required this.settings});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _url =
      TextEditingController(text: widget.settings.apiUrl);
  late final TextEditingController _household =
      TextEditingController(text: widget.settings.householdId ?? '');
  late bool _demo = widget.settings.demoMode;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _household.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await widget.settings.setDemoMode(_demo);

    // Demo rejimida server manzili tekshirilmaydi — u ishlatilmaydi ham.
    if (!_demo) {
      final u = _url.text.trim();
      final parsed = Uri.tryParse(u);
      if (parsed == null || !parsed.hasScheme || !parsed.hasAuthority) {
        setState(() =>
            _error = 'Manzil noto\'g\'ri. Masalan: https://api.misol.uz');
        return;
      }
      await widget.settings.setApiUrl(u);
      if (_household.text.trim().isNotEmpty) {
        await widget.settings.setHouseholdId(_household.text.trim());
      }
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sozlamalar')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            margin: EdgeInsets.zero,
            child: SwitchListTile(
              value: _demo,
              onChanged: (v) => setState(() => _demo = v),
              title: const Text('Demo rejimi',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text(
                'Serversiz ishlaydi. Kurslar o\'ylab topilgan — '
                'ilovani sinab ko\'rish uchun.',
                style: TextStyle(fontSize: 12.5),
              ),
            ),
          ),
          const SizedBox(height: 18),

          // Demo yoqiq bo'lsa server sozlamalari kerak emas — ularni
          // ko'rsatib turish faqat chalkashtiradi.
          if (!_demo) ...[
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Server manzili',
                helperText: 'Masalan: https://api.misol.uz',
                errorText: _error,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _household,
              decoration: const InputDecoration(
                labelText: 'Oila kodi',
                helperText:
                    'O\'tkazma va maqsadlar uchun. Kurslarni ko\'rishga shart emas.',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 22),
          ] else
            const Padding(
              padding: EdgeInsets.only(bottom: 22),
              child: Text(
                'Haqiqiy kurslarni ko\'rish uchun demo rejimini o\'chiring va '
                'server manzilini kiriting.',
                style: TextStyle(fontSize: 12.5, height: 1.5),
              ),
            ),

          FilledButton(onPressed: _save, child: const Text('Saqlash')),
        ],
      ),
    );
  }
}
