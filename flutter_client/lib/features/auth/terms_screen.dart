import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:flutter_client/core/app_theme.dart';
import 'package:flutter_client/core/toast.dart';
import 'package:flutter_client/data/api/api_exception.dart';
import 'package:flutter_client/data/providers.dart';

/// Крок онбордингу «accept_terms» (план v8.2 §3.7): лише згода з EULA / Privacy Policy.
///
/// Область тут більше не обирається — це робиться на вкладці «Карта» перед завантаженням
/// офлайн карти (ADR-016 §16.4, PO 2026-12-06).
class TermsScreen extends ConsumerStatefulWidget {
  const TermsScreen({super.key});

  @override
  ConsumerState<TermsScreen> createState() => _TermsScreenState();
}

class _TermsScreenState extends ConsumerState<TermsScreen> {
  bool _accepted = false;
  bool _submitting = false;

  Future<void> _submit() async {
    if (!_accepted || _submitting) return;
    setState(() => _submitting = true);
    try {
      await ref.read(meProvider.notifier).acceptTerms();
      // Далі роутер сам перейде за onboarding.next_step.
    } on ApiException catch (e) {
      if (mounted) showToast(context, e.userMessage, isError: true);
    } catch (_) {
      if (mounted) showToast(context, 'Не вдалося зберегти. Спробуйте ще раз.', isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = ref.watch(meProvider.select((m) => m.valueOrNull?.onboarding.nextStepLabel));
    return Scaffold(
      body: SafeArea(
        // великий шрифт / малий екран: усе гортається, «Продовжити» завжди досяжна; інакше — внизу екрана
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: math.max(0, box.maxHeight - 40)),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(label ?? 'Умови використання', style: AppTheme.screenTitle),
                      const SizedBox(height: 8),
                      Text(
                        'Грибний Радар допомагає планувати похід, але не замінює знань: '
                        'не їжте гриб, у якому не впевнені на 100%.',
                        style: TextStyle(color: AppTheme.textMuted),
                      ),
                      const SizedBox(height: 16),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CheckboxListTile(
                        key: const ValueKey('terms-accept'),
                        value: _accepted,
                        onChanged: (v) => setState(() => _accepted = v ?? false),
                        controlAffinity: ListTileControlAffinity.leading,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Я приймаю Умови використання та Політику конфіденційності'),
                      ),
                      const SizedBox(height: 8),
                      FilledButton(
                        key: const ValueKey('terms-continue'),
                        onPressed: _accepted && !_submitting ? _submit : null,
                        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                        child: _submitting
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                              )
                            : const Text('Продовжити'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
