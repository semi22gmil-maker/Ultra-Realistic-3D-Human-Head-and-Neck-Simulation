import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/theme/app_theme.dart';
import '../models/motion_models.dart';
import '../models/voice_models.dart';
import '../services/head_kinematics_controller.dart';
import '../services/voice_command_parser.dart';
import '../services/voice_command_service.dart';

/// Full voice-control cockpit: microphone hero card, live transcript,
/// safety tuning, phrase cheat-sheet and a rolling voice audit log.
class VoiceControlPanel extends StatefulWidget {
  const VoiceControlPanel({super.key});

  @override
  State<VoiceControlPanel> createState() => _VoiceControlPanelState();
}

class _VoiceControlPanelState extends State<VoiceControlPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  Future<void> _toggleMic() async {
    final voice = context.read<VoiceCommandService>();
    if (voice.isListening) {
      await voice.stopListening();
      return;
    }
    final started = await voice.startListening();
    if (!started && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            voice.errorText.isEmpty ? voice.statusText : voice.errorText,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final voice = context.watch<VoiceCommandService>();
    final head = context.watch<HeadKinematicsController>();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildMicHero(voice),
        const SizedBox(height: 12),
        if (!head.controlMode.isVoiceDriven) _buildModeWarning(head),
        if (!head.controlMode.isVoiceDriven) const SizedBox(height: 12),
        _buildSafetyCard(voice, head),
        const SizedBox(height: 12),
        _buildSettingsCard(voice),
        const SizedBox(height: 12),
        _buildQuickTestCard(voice),
        const SizedBox(height: 12),
        _buildPhraseBookCard(),
        const SizedBox(height: 12),
        _buildEventLogCard(voice),
      ],
    );
  }

  Widget _buildMicHero(VoiceCommandService voice) {
    final listening = voice.isListening;
    final accent = listening ? AppColors.emerald : AppColors.cyan;
    final last = voice.lastResult;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.bgSurface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: listening ? AppColors.emerald : AppColors.borderSubtle,
          width: listening ? 1.4 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              AnimatedBuilder(
                animation: _pulse,
                builder: (context, child) {
                  final t = listening ? _pulse.value : 0.0;
                  return Container(
                    width: 62,
                    height: 62,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent.withAlpha(
                        listening ? 30 + (t * 45).round() : 26,
                      ),
                      border: Border.all(
                        color: accent,
                        width: listening ? 1.6 + t * 2.2 : 1.2,
                      ),
                    ),
                    child: Icon(
                      listening
                          ? Icons.graphic_eq_rounded
                          : Icons.mic_none_rounded,
                      color: accent,
                      size: 28,
                    ),
                  );
                },
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      listening ? 'الاستماع الصوتي مُفعّل' : 'التحكم الصوتي للكرسي',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      voice.statusText,
                      style: TextStyle(
                        fontSize: 11,
                        color: listening
                            ? AppColors.emerald
                            : AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'أوامر مقبولة: ${voice.acceptedCount} • مرفوضة: ${voice.rejectedCount}',
                      style: AppTheme.mono(
                        size: 10,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            constraints: const BoxConstraints(minHeight: 46),
            decoration: BoxDecoration(
              color: AppColors.bgCanvas,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.borderSubtle),
            ),
            child: Text(
              voice.transcript.isEmpty
                  ? '… لم يُلتقط أي كلام بعد'
                  : voice.transcript,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                color: voice.transcript.isEmpty
                    ? AppColors.textMuted
                    : AppColors.textPrimary,
              ),
            ),
          ),
          if (last != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.emerald.withAlpha(30),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.emerald.withAlpha(140)),
              ),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: AppColors.emerald.withAlpha(56),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      voiceCommandCode(last),
                      style: AppTheme.mono(
                        size: 12,
                        weight: FontWeight.w900,
                        color: AppColors.emerald,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          last.summary,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          'مطابقة: «${last.matchedPhrase}» • ثقة ${(last.confidence * 100).round()}%',
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _toggleMic,
                  style: FilledButton.styleFrom(
                    backgroundColor: listening ? AppColors.red : AppColors.emerald,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  icon: Icon(
                    listening ? Icons.mic_off_rounded : Icons.mic_rounded,
                    size: 18,
                  ),
                  label: Text(
                    listening ? 'إيقاف الاستماع' : 'بدء التحكم بالصوت',
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                onPressed: voice.clearEvents,
                tooltip: 'مسح سجل الأوامر الصوتية',
                icon: const Icon(Icons.delete_sweep_rounded, size: 20),
              ),
            ],
          ),
          if (voice.errorText.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              voice.errorText,
              style: const TextStyle(fontSize: 10, color: AppColors.amber),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildModeWarning(HeadKinematicsController head) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.amber.withAlpha(30),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.amber.withAlpha(150)),
      ),
      child: Row(
        children: [
          const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.amber),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'أوامر القيادة الصوتية تُطبَّق في وضع «الأوامر الصوتية فقط». كلمة «توقف» تعمل دائماً في كل الأوضاع.',
              style: TextStyle(fontSize: 10.5, color: AppColors.textSecondary),
            ),
          ),
          const SizedBox(width: 6),
          TextButton(
            onPressed: () =>
                head.setControlMode(WheelchairControlMode.voiceOnly),
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 30),
            ),
            child: const Text('تفعيل', style: TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }

  Widget _buildSafetyCard(
    VoiceCommandService voice,
    HeadKinematicsController head,
  ) {
    final active = head.isVoiceCommandActive;
    final accent = active ? AppColors.emerald : AppColors.textMuted;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bgSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        children: [
          Icon(
            active ? Icons.record_voice_over_rounded : Icons.voice_over_off_rounded,
            size: 20,
            color: accent,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  active
                      ? 'أمر صوتي نشط: ${head.motionData.voiceCommand.arLabel}'
                      : 'لا يوجد أمر صوتي نشط (توقف تلقائي)',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: active ? AppColors.emerald : AppColors.textSecondary,
                  ),
                ),
                Text(
                  'مهلة أمان الأمر الصوتي: ${describeVoiceTtl(head.voiceCommandTtlMs)} — بعدها يتوقف الكرسي تلقائياً',
                  style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsCard(VoiceCommandService voice) {
    final settings = voice.settings;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      decoration: BoxDecoration(
        color: AppColors.bgSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _VoiceSectionLabel('لغة التعرف على الصوت'),
          const SizedBox(height: 6),
          Row(
            children: VoiceLanguage.values.map((lang) {
              final selected = settings.language == lang;
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: InkWell(
                    onTap: () =>
                        voice.updateSettings(settings.copyWith(language: lang)),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected
                            ? AppColors.cyan.withAlpha(46)
                            : AppColors.bgElevated,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: selected
                              ? AppColors.cyan
                              : AppColors.borderSubtle,
                        ),
                      ),
                      child: Text(
                        '${lang.badge} • ${lang.label}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: selected
                              ? AppColors.cyan
                              : AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'الاستماع المستمر (إعادة التشغيل التلقائي)',
              style: TextStyle(fontSize: 11.5, color: AppColors.textPrimary),
            ),
            value: settings.continuousListening,
            onChanged: (v) =>
                voice.updateSettings(settings.copyWith(continuousListening: v)),
          ),
          SwitchListTile.adaptive(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'تفعيل بكلمة تنبيه إلزامية',
              style: TextStyle(fontSize: 11.5, color: AppColors.textPrimary),
            ),
            subtitle: Text(
              'مثال: «${settings.wakeWordLabel}» ثم الأمر — يمنع التفعيل العشوائي',
              style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
            ),
            value: settings.requireWakeWord,
            onChanged: (v) =>
                voice.updateSettings(settings.copyWith(requireWakeWord: v)),
          ),
          SwitchListTile.adaptive(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'التعرف على الجهاز فقط (بدون إنترنت)',
              style: TextStyle(fontSize: 11.5, color: AppColors.textPrimary),
            ),
            subtitle: const Text(
              'يتطلب تنزيل حزمة اللغة العربية داخل خدمة التعرف على الهاتف',
              style: TextStyle(fontSize: 10, color: AppColors.textMuted),
            ),
            value: settings.onDeviceOnly,
            onChanged: (v) =>
                voice.updateSettings(settings.copyWith(onDeviceOnly: v)),
          ),
          const SizedBox(height: 2),
          _VoiceSliderRow(
            label: 'أدنى نسبة ثقة للقبول',
            value: settings.minConfidence,
            min: 0.2,
            max: 0.9,
            display: '${(settings.minConfidence * 100).round()}%',
            onChanged: (v) =>
                voice.updateSettings(settings.copyWith(minConfidence: v)),
          ),
          _VoiceSliderRow(
            label: 'مهلة أمان الأمر الصوتي',
            value: settings.commandTtlMs.toDouble(),
            min: 600,
            max: 3000,
            display: describeVoiceTtl(settings.commandTtlMs),
            onChanged: (v) => voice.updateSettings(
              settings.copyWith(commandTtlMs: v.round()),
            ),
          ),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  Widget _buildQuickTestCard(VoiceCommandService voice) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bgSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _VoiceSectionLabel('اختبار سريع بدون ميكروفون'),
          const SizedBox(height: 2),
          const Text(
            'اضغط أي عبارة لتشغيلها عبر نفس مسار معالجة الصوت الحقيقي.',
            style: TextStyle(fontSize: 10, color: AppColors.textMuted),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: VoiceCommandParser.quickTestPhrases
                .map(
                  (phrase) => InkWell(
                    onTap: () => voice.simulatePhrase(phrase),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.bgElevated,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.borderSubtle),
                      ),
                      child: Text(
                        phrase,
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildPhraseBookCard() {
    final book = VoiceCommandParser.phraseBook;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.bgSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _VoiceSectionLabel('جدول العبارات المدعومة'),
          for (final entry in book.entries) ...[
            const SizedBox(height: 8),
            Text(
              entry.key,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: AppColors.cyan,
              ),
            ),
            const SizedBox(height: 4),
            ...entry.value.map(
              (line) => Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  '• $line',
                  style: const TextStyle(
                    fontSize: 10.5,
                    height: 1.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEventLogCard(VoiceCommandService voice) {
    final events = voice.events.take(8).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _VoiceSectionLabel('سجل الأوامر الصوتية'),
        const SizedBox(height: 6),
        if (events.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Text(
              'لا توجد أوامر صوتية بعد — اضغط الميكروفون وقل «تقدم» أو «توقف».',
              style: TextStyle(fontSize: 11, color: AppColors.textMuted),
            ),
          )
        else
          ...events.map((event) {
            final color =
                event.accepted ? AppColors.emerald : AppColors.textMuted;
            return Container(
              margin: const EdgeInsets.only(bottom: 5),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: AppColors.bgSurface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: event.accepted
                      ? AppColors.emerald.withAlpha(90)
                      : AppColors.borderSubtle,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    event.accepted
                        ? Icons.check_circle_rounded
                        : Icons.remove_circle_outline_rounded,
                    size: 15,
                    color: color,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          event.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: event.accepted
                                ? AppColors.textPrimary
                                : AppColors.textMuted,
                          ),
                        ),
                        Text(
                          '«${event.rawTranscript}» • ${event.reason}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    event.timestamp,
                    style: AppTheme.mono(size: 9.5, color: AppColors.textMuted),
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }
}

class _VoiceSectionLabel extends StatelessWidget {
  const _VoiceSectionLabel(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        color: AppColors.textSecondary,
      ),
    );
  }
}

class _VoiceSliderRow extends StatelessWidget {
  const _VoiceSliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.display,
    required this.onChanged,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String display;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 126,
          child: Text(
            label,
            style: const TextStyle(fontSize: 10.5, color: AppColors.textSecondary),
          ),
        ),
        Expanded(
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(trackHeight: 3),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              activeColor: AppColors.cyan,
              onChanged: onChanged,
            ),
          ),
        ),
        SizedBox(
          width: 44,
          child: Text(
            display,
            textAlign: TextAlign.end,
            style: AppTheme.mono(size: 10.5, color: AppColors.cyan),
          ),
        ),
      ],
    );
  }
}
