import 'package:desengastando/core/formatters/date_labels.dart';
import 'package:desengastando/data/database/app_database.dart';
import 'package:desengastando/features/investments/data/investments_providers.dart';
import 'package:desengastando/features/investments/data/market_rates_dao.dart';
import 'package:desengastando/features/investments/domain/investment_rate.dart';
import 'package:desengastando/features/investments/domain/rate_key.dart';
import 'package:desengastando/features/investments/presentation/form_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// As que a pessoa vê e pode editar. A TR fica de fora: é quase zero e só
/// ajusta a poupança.
const List<RateKey> _visibleRates = [
  RateKey.cdi,
  RateKey.selic,
  RateKey.ipca12m,
];

extension on List<MarketRate> {
  MarketRate? of(RateKey key) {
    for (final rate in this) {
      if (rate.key == key.name) return rate;
    }
    return null;
  }
}

String _origin(MarketRate rate) {
  if (rate.isManual) return 'digitado por você';
  final fetchedAt = rate.fetchedAt;
  if (fetchedAt == null) return '';
  final source = rate.source == 'bcb' ? 'Banco Central' : 'BrasilAPI';
  final day = DateLabels.day(fetchedAt).toLowerCase();
  return 'atualizado $day às ${DateFormat.Hm('pt_BR').format(fetchedAt)} '
      '($source)';
}

/// Taxas em uso, com a origem. Tocar abre a edição.
class RatesCard extends ConsumerWidget {
  const RatesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final rates = ref.watch(marketRatesProvider).value ?? const <MarketRate>[];
    final cdi = rates.of(RateKey.cdi);
    String? describe(RateKey key) {
      final value = rates.of(key)?.effectivePercent;
      if (value == null) return null;
      final label = key == RateKey.ipca12m ? 'IPCA' : key.label;
      return '$label ${InvestmentRate.percent(value)}';
    }

    final known = [for (final key in _visibleRates) ?describe(key)];
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Icon(Icons.percent_rounded, color: theme.colorScheme.primary),
        title: Text(
          known.isEmpty ? 'Sem as taxas de mercado' : known.join(' · '),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        subtitle: Text(
          known.isEmpty
              ? 'Conecte à internet ou toque para digitar.'
              : cdi == null
              ? 'Toque para ver ou editar'
              : 'CDI ${_origin(cdi)}',
        ),
        trailing: const Icon(Icons.edit_outlined, size: 20),
        onTap: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useRootNavigator: true,
          useSafeArea: true,
          showDragHandle: true,
          builder: (_) => _RatesSheet(rates: rates),
        ),
      ),
    );
  }
}

class _RatesSheet extends ConsumerStatefulWidget {
  const _RatesSheet({required this.rates});

  final List<MarketRate> rates;

  @override
  ConsumerState<_RatesSheet> createState() => _RatesSheetState();
}

class _RatesSheetState extends ConsumerState<_RatesSheet> {
  late final Map<RateKey, TextEditingController> _fields = {
    for (final key in _visibleRates)
      key: TextEditingController(
        text: switch (widget.rates.of(key)?.manualPercent) {
          final value? => value.toString().replaceAll('.', ','),
          null => '',
        },
      )..addListener(() => setState(() {})),
  };

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  /// Vazio = usar a buscada; senão, um percentual plausível.
  bool _valid(String text) {
    if (text.trim().isEmpty) return true;
    final value = InvestmentRate.parsePercent(text);
    return value != null && value >= 0 && value <= 100;
  }

  Future<void> _save() async {
    final dao = ref.read(marketRatesDaoProvider);
    final navigator = Navigator.of(context);
    for (final MapEntry(:key, value: field) in _fields.entries) {
      final value = InvestmentRate.parsePercent(field.text);
      if (value != widget.rates.of(key)?.manualPercent) {
        await dao.setManual(key, value);
      }
    }
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final valid = _fields.values.every((f) => _valid(f.text));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Taxas de mercado',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            const MutedText(
              'Vêm do Banco Central quando você abre a aba. Se quiser, digite '
              'a sua: ela vale até você apagar o campo.',
            ),
            for (final MapEntry(:key, value: field) in _fields.entries) ...[
              const SizedBox(height: 16),
              TextField(
                key: Key('rate-${key.name}'),
                controller: field,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[0-9.,]')),
                ],
                decoration: InputDecoration(
                  labelText: key.label,
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  hintText: switch (widget.rates.of(key)?.annualPercent) {
                    final value? => InvestmentRate.percent(
                      value,
                    ).replaceAll('%', ''),
                    null => 'indisponível',
                  },
                  suffixText: '% a.a.',
                  errorText: _valid(field.text) ? null : 'Confira a taxa',
                ),
              ),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: valid ? _save : null,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
  }
}
