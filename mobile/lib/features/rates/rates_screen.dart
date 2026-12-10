import 'package:flutter/material.dart';
import 'dart:async';
import '../../core/api_client.dart';
import '../../core/cbu_client.dart';
import '../../core/demo_api.dart';
import '../../core/demo_data.dart';
import '../../core/money.dart';
import '../../models/comparison.dart';
import '../../models/corridor.dart';
import 'country_picker.dart';

/// Asosiy ekran.
///
/// Yuqorida yo'nalish va summa: summa oldindan namunaviy qiymat bilan
/// to'ldirilgan (~100 USD ekvivalenti), foydalanuvchi uni o'chirib o'z
/// summasini kiritadi va ro'yxat darhol qayta hisoblanadi.
class RatesScreen extends StatefulWidget {
  final ApiClient api;
  final Future<void> Function(BuildContext context)? onOpenSettings;
  /// Tanlangan yo'nalish o'zgarganda — "Yubordim" ekrani shuni oladi
  final void Function(String corridorId)? onCorridorChanged;
  const RatesScreen({
    super.key,
    required this.api,
    this.onOpenSettings,
    this.onCorridorChanged,
  });

  @override
  State<RatesScreen> createState() => _RatesScreenState();
}

class _RatesScreenState extends State<RatesScreen> {
  final _amount = TextEditingController();
  Timer? _debounce;

  List<SendOption> _options = [];
  SendOption? _from;
  CountryInfo? _to;
  Comparison? _result;
  String? _error;
  bool _loading = true;
  bool _userTyped = false;
  String _method = 'ALL';

  /// Rasmiy kurs TO'G'RIDAN-TO'G'RI Markaziy bankdan olinadi — server
  /// kerak emas, kalit kerak emas. Demo rejimida ham bu raqam HAQIQIY.
  final CbuClient _cbu = CbuClient();
  OfficialRate? _official;
  String? _officialError;
  bool _officialLoading = false;

  /// Dollar tayanchi — ko'pchilik "100 dollar qancha won" deb o'ylaydi,
  /// shuning uchun bu asosiy ko'rsatkich, won↔so'm esa qo'shimcha.
  UsdAnchor? _anchor;

  /// Oluvchi qaysi valyutada oladi. `null` — standart (davlat valyutasi).
  /// O'zbekistonda so'm ham, dollar ham bo'ladi va kurslari boshqacha.
  String? _payout;

  List<String> get _payoutOptions =>
      _to == null ? const [] : demoPayoutCurrencies(_to!.code);

  String get _activePayout => _payout ?? (_payoutOptions.isEmpty ? '' : _payoutOptions.first);

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _amount.dispose();
    _cbu.close();
    super.dispose();
  }

  /// Markaziy bank kursi. Yiqilsa ro'yxatga TEGMAYDI — taqqoslash ishlaydi,
  /// faqat o'lchov chizig'i ko'rinmaydi.
  Future<void> _loadOfficial() async {
    final send = _from?.country.currency;
    // Tanlangan qabul valyutasi — davlat valyutasi emas. Dollar tanlansa
    // o'lchov chizig'i ham dollar bo'yicha ko'rsatilishi kerak.
    final recv = _activePayout.isEmpty ? _to?.currency : _activePayout;
    if (send == null || recv == null || send == recv) return;

    setState(() {
      _officialLoading = true;
      _officialError = null;
    });
    try {
      final r = await _cbu.rate(send, recv);
      // Dollar tayanchi yuboruvchi valyuta uchun — USD bo'lsa kerak emas
      UsdAnchor? a;
      if (send != 'USD') {
        a = await _cbu.usdAnchor(
          send,
          localMinorDigits: Money.digitsOf(send),
        );
      }
      if (!mounted) return;
      setState(() {
        _official = r;
        _anchor = a;
        _officialLoading = false;
      });
    } on CbuFailure catch (e) {
      if (!mounted) return;
      setState(() {
        _official = null;
        _anchor = null;
        _officialError = e.reason;
        _officialLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _official = null;
        _anchor = null;
        _officialError = 'Rasmiy kurs olinmadi';
        _officialLoading = false;
      });
    }
  }

  /// Dollar tugmasi bosilganda: shuncha dollarga teng mahalliy summani
  /// maydonga yozadi va ro'yxatni qayta hisoblaydi.
  void _fillFromUsd(int usd) {
    final a = _anchor;
    if (a == null) return;
    final send = _from?.country.currency;
    if (send == null) return;

    final minor = anchorMinor(a.perUsd, usd, Money.digitsOf(send));
    _amount.text = Money(minor, send).formatted;
    _userTyped = true;
    _debounce?.cancel();
    _load();
  }

  /// Kiritilgan summa qancha dollar — maydon ostida ko'rinadi.
  String? _enteredAsUsd() {
    final a = _anchor;
    final send = _from?.country.currency;
    final r = _result;
    if (a == null || send == null || r == null) return null;
    try {
      return a.toUsdMajor(r.amountSend.minor, Money.digitsOf(send));
    } catch (_) {
      return null;
    }
  }

  Future<void> _bootstrap() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final opts = await widget.api.countries();
      if (opts.isEmpty) throw ApiException(200, 'koridor yo\'q');
      // Koreyadan boshlaymiz, bo'lmasa birinchisidan
      final start = opts.firstWhere(
        (o) => o.country.code == 'KR',
        orElse: () => opts.first,
      );
      final to = start.to.firstWhere(
        (c) => c.code == 'UZ',
        orElse: () => start.to.first,
      );
      setState(() {
        _options = opts;
        _from = start;
        _to = to;
      });
      await _load(resetAmount: true);
    } on ApiException catch (e) {
      setState(() {
        _error = 'Server javob bermadi (${e.status})';
        _loading = false;
      });
    } catch (_) {
      setState(() {
        _error = 'Serverga ulanmadi';
        _loading = false;
      });
    }
  }

  String get _corridorId => '${_from!.country.code}-${_to!.code}';

  Future<void> _load({bool resetAmount = false}) async {
    if (_from == null || _to == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await widget.api.comparison(
        _corridorId,
        amountMajor: resetAmount || !_userTyped ? null : _amount.text,
        payoutCurrency: _payout,
      );
      if (!mounted) return;
      widget.onCorridorChanged?.call(_corridorId);
      // Rasmiy kurs alohida yuklanadi va kutilmaydi: u yiqilsa ham
      // taqqoslash ro'yxati ko'rinishi kerak.
      unawaited(_loadOfficial());
      setState(() {
        _result = r;
        _loading = false;
        if (resetAmount || !_userTyped) {
          // Server qaytargan namunaviy qiymatni maydonga yozamiz
          _amount.text = r.amountSend.formatted;
          _userTyped = false;
        }
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Yuklanmadi (${e.status})';
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Serverga ulanmadi';
        _loading = false;
      });
    }
  }

  void _onAmountChanged(String _) {
    _userTyped = true;
    _debounce?.cancel();
    // Har bir harfda so'rov yubormaslik uchun kechiktirib yuboramiz
    _debounce = Timer(const Duration(milliseconds: 350), () => _load());
  }

  Future<void> _pick({required bool isFrom}) async {
    final items = isFrom
        ? _options.map((o) => o.country).toList()
        : (_from?.to ?? const <CountryInfo>[]);
    final selected = await showCountryPicker(
      context,
      title: isFrom ? 'Qayerdan' : 'Qayerga',
      items: items,
      currentCode: isFrom ? _from?.country.code : _to?.code,
    );
    if (selected == null) return;

    setState(() {
      if (isFrom) {
        _from = _options.firstWhere((o) => o.country.code == selected.code);
        if (!_from!.to.any((c) => c.code == _to?.code)) {
          _to = _from!.to.first;
          _payout = null;
        }
      } else {
        _to = selected;
        _payout = null;
      }
      _method = 'ALL';
    });
    await _load(resetAmount: true);
  }

  Future<void> _swap() async {
    final target = _options.where((o) => o.country.code == _to?.code);
    if (target.isEmpty ||
        !target.first.to.any((c) => c.code == _from?.country.code)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Teskari yo\'nalish hali qo\'shilmagan.')),
      );
      return;
    }
    final newTo = _from!.country;
    setState(() {
      _from = target.first;
      _to = newTo;
      _payout = null;
      _method = 'ALL';
    });
    await _load(resetAmount: true);
  }

  List<ComparisonRow> get _rows {
    final all = _result?.rows ?? const <ComparisonRow>[];
    if (_method == 'ALL') return all;
    return all.where((r) => r.payoutMethod == _method).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chiroq'),
        actions: [
          if (widget.onOpenSettings != null)
            IconButton(
              icon: const Icon(Icons.settings_outlined),
              tooltip: 'Sozlamalar',
              onPressed: () async {
                await widget.onOpenSettings!(context);
                if (mounted) _bootstrap();
              },
            ),
        ],
      ),
      body: Column(
        children: [
          if (widget.api is DemoApiClient) _demoBanner(),
          if (_from != null && _to != null) _entry(),
          _payoutPicker(),
          _usdAnchorBar(),
          _officialLine(),
          Expanded(child: _results()),
        ],
      ),
    );
  }

  /// Dollar tayanchi — eng ko'p ishlatiladigan o'lchov.
  ///
  /// Ko'pchilik uyga pul yuborganda won↔so'm kursiga qaramaydi: "100 dollar
  /// qancha won" ni ko'radi va shunga moslab jo'natadi, chunki uyda dollar
  /// olinadi. Shuning uchun bu qator so'm kursidan YUQORIDA turadi va
  /// tugmalari summani to'g'ridan to'g'ri to'ldiradi.
  Widget _usdAnchorBar() {
    final a = _anchor;
    final send = _from?.country.currency;
    if (a == null || send == null || send == 'USD') return const SizedBox.shrink();

    final cs = Theme.of(context).colorScheme;
    final enteredUsd = _enteredAsUsd();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: .45),
        border: Border(top: BorderSide(color: cs.outlineVariant, width: .5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('\$1 = ${a.perUsd.display(maxFrac: 2)} $send',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              const SizedBox(width: 10),
              if (enteredUsd != null)
                Expanded(
                  child: Text('kiritilgani ≈ \$$enteredUsd',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('Dollarga moslash:',
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
              const SizedBox(width: 8),
              ...[100, 200, 300, 500].map(
                (u) => Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _usdChip(u, send),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _usdChip(int usd, String send) {
    final a = _anchor!;
    final minor = anchorMinor(a.perUsd, usd, Money.digitsOf(send));
    return ActionChip(
      label: Text('\$$usd', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      tooltip: '${Money(minor, send).display}',
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      onPressed: () => _fillFromUsd(usd),
    );
  }

  /// Qabul valyutasi tanlovi.
  ///
  /// Bitta variant bo'lsa ko'rsatilmaydi — ortiqcha tugma bo'lib qoladi.
  /// Ikkitadan ko'p bo'lsa (O'zbekistonda so'm/dollar) tanlov majburiy,
  /// chunki dollar oladigan odamga so'm kursi bo'yicha tartiblangan
  /// ro'yxat butunlay noto'g'ri javob beradi.
  Widget _payoutPicker() {
    final opts = _payoutOptions;
    if (opts.length < 2) return const SizedBox.shrink();

    final cs = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Row(
        children: [
          Text('Oluvchi oladi:',
              style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant)),
          const SizedBox(width: 10),
          ...opts.map((c) {
            final active = c == _activePayout;
            return Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(
                label: Text(c, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                selected: active,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onSelected: (_) {
                  if (active) return;
                  setState(() => _payout = c);
                  _load(resetAmount: false);
                  unawaited(_loadOfficial());
                },
              ),
            );
          }),
        ],
      ),
    );
  }

  /// Markaziy bank kursi — o'lchov chizig'i.
  ///
  /// Bu raqam DEMO EMAS, haqiqiy: to'g'ridan-to'g'ri cbu.uz dan olinadi.
  /// Lekin unga pul jo'natib BO'LMAYDI — kanallar o'z ustamasini qo'shadi.
  /// Shuning uchun ro'yxatning ichida emas, ustida alohida turadi va
  /// "taklif" emas, "o'lchov" sifatida yozilgan.
  Widget _officialLine() {
    if (_from == null || _to == null) return const SizedBox.shrink();
    final send = _from!.country.currency;
    final recv = _activePayout.isEmpty ? _to!.currency : _activePayout;
    if (send == recv) return const SizedBox.shrink();

    final cs = Theme.of(context).colorScheme;
    final r = _official;

    final String text;
    final IconData icon;
    Color color = cs.onSurfaceVariant;

    if (r != null) {
      final stale = r.isStale(DateTime.now());
      text = '1 $send = ${r.rate.display()} $recv  ·  Markaziy bank'
          '${r.path == 'PIVOT:UZS' ? ' (so\'m orqali)' : ''}'
          '${stale ? '  ·  eski' : ''}';
      icon = stale ? Icons.history : Icons.verified_outlined;
      if (stale) color = cs.error;
    } else if (_officialLoading) {
      text = 'Rasmiy kurs olinmoqda…';
      icon = Icons.cloud_download_outlined;
    } else if (_officialError != null) {
      text = 'Rasmiy kurs olinmadi — $_officialError';
      icon = Icons.cloud_off_outlined;
      color = cs.error;
    } else {
      return const SizedBox.shrink();
    }

    return InkWell(
      onTap: r == null ? _loadOfficial : () => _showOfficialDetail(r),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                text,
                style: TextStyle(fontSize: 11.5, color: color, fontWeight: FontWeight.w500),
              ),
            ),
            if (r != null)
              Icon(Icons.chevron_right, size: 15, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  /// Nega bu kursni olib bo'lmasligini tushuntiradi — eng ko'p
  /// adashtiradigan joy shu.
  void _showOfficialDetail(OfficialRate r) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Markaziy bank kursi',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Text('1 ${r.base} = ${r.rate.display(maxFrac: 6)} ${r.quote}',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 14),
            _detailRow('Manba', "O'zbekiston Respublikasi Markaziy banki"),
            _detailRow('E\'lon sanasi', _fmtDate(r.asOf)),
            _detailRow('Olingan vaqt', '${r.ageMinutes(DateTime.now())} daqiqa oldin'),
            if (r.path == 'PIVOT:UZS')
              _detailRow('Hisoblash', "So'm orqali ko'paytirilgan"),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.errorContainer.withValues(alpha: .5),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Text(
                'Bu kursga pul jo\'natib bo\'lmaydi. Rasmiy kurs — o\'lchov '
                'chizig\'i. Hanpass, Sentbe, GME va banklar o\'z ustamasini '
                'qo\'shadi, shuning uchun ularning kursi bundan pastroq '
                'bo\'ladi. Quyidagi ro\'yxat — haqiqatda jo\'natish mumkin '
                'bo\'lgan variantlar.',
                style: TextStyle(fontSize: 12.5, height: 1.45),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(String k, String v) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 110,
              child: Text(k,
                  style: TextStyle(
                      fontSize: 12.5,
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ),
            Expanded(child: Text(v, style: const TextStyle(fontSize: 12.5))),
          ],
        ),
      );

  static String _fmtDate(DateTime d) {
    final l = d.toLocal();
    return '${l.day.toString().padLeft(2, '0')}.'
        '${l.month.toString().padLeft(2, '0')}.${l.year}';
  }

  /// Demo rejimida raqamlar o'ylab topilgan — buni yashirish mumkin emas.
  Widget _demoBanner() {
    return Container(
      width: double.infinity,
      color: Theme.of(context).colorScheme.primary.withValues(alpha: .13),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      child: Row(
        children: [
          Icon(Icons.info_outline,
              size: 15, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              'Demo rejimi — kanal kurslari o\'ylab topilgan. '
              'Markaziy bank kursi haqiqiy.',
              style: TextStyle(
                fontSize: 11.5,
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _entry() {
    final cur = _from!.country.currency;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: _leg(_from!.country, 'Qayerdan', () => _pick(isFrom: true))),
              IconButton(
                onPressed: _swap,
                icon: const Icon(Icons.swap_horiz),
                tooltip: 'Teskari',
              ),
              Expanded(child: _leg(_to!, 'Qayerga', () => _pick(isFrom: false))),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _amount,
                  keyboardType: TextInputType.number,
                  onChanged: _onAmountChanged,
                  onTap: () {
                    // Namunaviy qiymat bosilganda butunlay tanlanadi
                    if (!_userTyped) {
                      _amount.selection = TextSelection(
                        baseOffset: 0,
                        extentOffset: _amount.text.length,
                      );
                    }
                  },
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    color: _userTyped
                        ? null
                        : Theme.of(context).textTheme.bodySmall?.color,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Qancha yuborasiz',
                    suffixText: cur,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                onPressed: () {
                  _amount.clear();
                  _userTyped = true;
                  setState(() {});
                },
                icon: const Icon(Icons.close),
                tooltip: 'Tozalash',
              ),
            ],
          ),
          const SizedBox(height: 7),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              _userTyped
                  ? '${_rows.length} kanal taqqoslandi'
                  : 'Namunaviy summa — o\'chirib o\'z summangizni kiriting',
              style: TextStyle(
                fontSize: 12,
                color: _userTyped
                    ? Theme.of(context).textTheme.bodySmall?.color
                    : Theme.of(context).colorScheme.primary,
                fontWeight: _userTyped ? null : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _leg(CountryInfo c, String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          border: Border.all(color: Theme.of(context).dividerColor),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            Text(c.flag, style: const TextStyle(fontSize: 19)),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontSize: 10)),
                  Text(
                    c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _results() {
    if (_loading && _result == null) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ListView(
        children: [
          const SizedBox(height: 80),
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Text(_error!, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  Text(
                    'Server manzili: ${widget.api.baseUrl}',
                    style: const TextStyle(fontSize: 12),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: _bootstrap, child: const Text('Qayta urinish')),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final rows = _rows;
    final r = _result;
    if (r == null || rows.isEmpty) {
      return ListView(
        children: const [
          SizedBox(height: 80),
          Padding(
            padding: EdgeInsets.all(28),
            child: Text(
              'Bu yo\'nalish uchun hali o\'lchov kiritilmagan.\n\n'
              'Kurslar qo\'lda o\'lchanadi va serverga yuklanadi.',
              textAlign: TextAlign.center,
              style: TextStyle(height: 1.6),
            ),
          ),
        ],
      );
    }

    final best = rows.first;
    return RefreshIndicator(
      onRefresh: () => _load(),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Eng ko\'p yetkazadi',
              style: TextStyle(
                  fontSize: 11,
                  letterSpacing: .5,
                  color: Theme.of(context).textTheme.bodySmall?.color)),
          const SizedBox(height: 2),
          Text(
            best.recvNormalized.display,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          Text('${best.displayName} · ${_methodLabel(best.payoutMethod)}',
              style: const TextStyle(fontSize: 12)),
          const SizedBox(height: 14),
          _methodFilter(),
          if (rows.length > 1) ...[
            const SizedBox(height: 14),
            _spreadNote(r, rows),
          ],
          const SizedBox(height: 14),
          ...rows.asMap().entries.map((e) => _row(e.key, e.value, best)),
          const SizedBox(height: 16),
          Text(
            'Tartib faqat qo\'lga tekkan summa bo\'yicha. Reklama uchun o\'rin '
            'sotilmaydi — eng yuqoridagi kanal eng ko\'p to\'laydigan emas, '
            'eng ko\'p pul yetkazadigan.',
            style: TextStyle(
                fontSize: 11.5,
                height: 1.5,
                color: Theme.of(context).textTheme.bodySmall?.color),
          ),
        ],
      ),
    );
  }

  Widget _methodFilter() {
    final avail = {
      for (final r in _result?.rows ?? const <ComparisonRow>[])
        if (r.payoutMethod != null) r.payoutMethod!
    };
    if (avail.length < 2) return const SizedBox.shrink();
    final keys = ['ALL', ...avail];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: keys
            .map((k) => Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(_methodLabel(k == 'ALL' ? null : k)),
                    selected: _method == k,
                    onSelected: (_) => setState(() => _method = k),
                  ),
                ))
            .toList(),
      ),
    );
  }

  Widget _spreadNote(Comparison r, List<ComparisonRow> rows) {
    final worst = rows.last;
    final diff = Money(
      best(rows).recvNormalized.minor - worst.recvNormalized.minor,
      r.recvCurrency,
    );
    final annual = Money(diff.minor * BigInt.from(12), r.recvCurrency);
    final pct = worst.recvNormalized.minor == BigInt.zero
        ? 0.0
        : (best(rows).recvNormalized.minor / worst.recvNormalized.minor - 1) * 100;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        'Eng yaxshi va eng yomon orasidagi farq: ${pct.toStringAsFixed(1)}%.\n'
        'Yiliga 12 o\'tkazmada — ${annual.display}.',
        style: const TextStyle(fontSize: 12.5, height: 1.5),
      ),
    );
  }

  ComparisonRow best(List<ComparisonRow> rows) => rows.first;

  Widget _row(int i, ComparisonRow row, ComparisonRow best) {
    final isFirst = i == 0;
    final gap = best.recvNormalized.minor == BigInt.zero
        ? 0.0
        : (row.recvNormalized.minor / best.recvNormalized.minor - 1) * 100;
    return Card(
      elevation: isFirst ? 1 : 0,
      color: isFirst
          ? Theme.of(context).colorScheme.primary.withValues(alpha: .10)
          : null,
      margin: const EdgeInsets.only(bottom: 7),
      child: ListTile(
        leading: CircleAvatar(
          radius: 14,
          backgroundColor: isFirst
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).dividerColor,
          child: Text('${i + 1}', style: const TextStyle(fontSize: 11)),
        ),
        title: Text(row.displayName,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
        subtitle: Wrap(spacing: 8, children: [
          Text(_methodLabel(row.payoutMethod), style: const TextStyle(fontSize: 11)),
          if (row.isPromotional)
            const Text('promo', style: TextStyle(fontSize: 11)),
          if (row.isStale)
            Text('${row.staleHours} soat oldin', style: const TextStyle(fontSize: 11)),
          if (row.etaMinutes != null)
            Text(_eta(row.etaMinutes!), style: const TextStyle(fontSize: 11)),
        ]),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(row.recvNormalized.formatted,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: isFirst ? FontWeight.w700 : FontWeight.w500,
                  color: isFirst ? Theme.of(context).colorScheme.primary : null,
                )),
            if (!isFirst)
              Text('${gap.toStringAsFixed(1)}%',
                  style: const TextStyle(fontSize: 10.5)),
          ],
        ),
      ),
    );
  }

  static String _methodLabel(String? code) {
    switch (code) {
      case 'CARD':
        return 'Kartaga';
      case 'BANK_ACCOUNT':
        return 'Bank hisobiga';
      case 'CASH_PICKUP':
        return 'Naqd olish';
      case 'CASH_DELIVERY':
        return 'Uyga yetkazish';
      case 'WALLET':
        return 'Mobil hamyon';
      case 'MOBILE_TOPUP':
        return 'Telefon hisobiga';
      case null:
        return 'Hammasi';
      default:
        return code;
    }
  }

  static String _eta(int minutes) {
    if (minutes < 60) return '$minutes daqiqa';
    if (minutes < 1440) return '${(minutes / 60).round()} soat';
    return '${(minutes / 1440).round()} kun';
  }
}
