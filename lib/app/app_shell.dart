import 'dart:async';

import 'package:desengastando/app/glass_nav_bar.dart';
import 'package:desengastando/features/investments/data/investments_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

/// Estrutura com a barra de abas flutuante; cada aba mantém sua pilha.
class AppShell extends ConsumerWidget {
  const AppShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  static const _investmentsIndex = 3;

  static const _items = [
    GlassNavItem(
      icon: Icons.pie_chart_outline_rounded,
      selectedIcon: Icons.pie_chart_rounded,
      label: 'Resumo',
    ),
    GlassNavItem(
      icon: Icons.receipt_long_outlined,
      selectedIcon: Icons.receipt_long_rounded,
      label: 'Lançamentos',
    ),
    GlassNavItem(
      icon: Icons.savings_outlined,
      selectedIcon: Icons.savings_rounded,
      label: 'Orçamentos',
    ),
    GlassNavItem(
      icon: Icons.show_chart_rounded,
      selectedIcon: Icons.auto_graph_rounded,
      label: 'Investimentos',
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      // O conteúdo passa por trás da barra de vidro. O Scaffold soma a
      // altura dela em `MediaQuery.padding`, que as listas usam para o
      // último item não ficar escondido.
      extendBody: true,
      body: Builder(
        builder: (context) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            // O FAB de cada aba se posiciona pelo `viewPadding`.
            data: media.copyWith(
              viewPadding: media.viewPadding.copyWith(
                bottom: media.padding.bottom + 12,
              ),
            ),
            child: navigationShell,
          );
        },
      ),
      bottomNavigationBar: GlassNavBar(
        items: _items,
        currentIndex: navigationShell.currentIndex,
        onSelected: (index) {
          if (index == _investmentsIndex) {
            // Só vai à internet se as taxas tiverem mais de 12 horas.
            unawaited(ref.read(marketRatesServiceProvider).refresh());
          }
          navigationShell.goBranch(
            index,
            // Tocar na aba atual volta para a raiz dela.
            initialLocation: index == navigationShell.currentIndex,
          );
        },
      ),
    );
  }
}
