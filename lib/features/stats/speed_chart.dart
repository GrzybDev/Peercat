import 'dart:math';

import 'package:collection/collection.dart';

import 'package:material_ui/material_ui.dart';
import 'package:peercat/app/theme/peercat_colors.dart';
import 'package:peercat/app/theme/tokens.dart';
import 'package:peercat/app/widgets/motion.dart';
import 'package:peercat/core/format.dart';
import 'package:peercat/features/sessions/speed_history.dart';
import 'package:peercat/l10n/app_localizations.dart';

/// The name of a range the chart can show, such as "10 min" or "24 h".
///
/// [strings] the texts of the user's language.
/// [span] the range, in whole minutes or hours.
String spanLabel(AppLocalizations strings, Duration span) => span.inHours > 0
    ? strings.chartSpanHours(span.inHours)
    : strings.chartSpanMinutes(span.inMinutes);

/// A line of a chart's legend with what it stands for.
class LegendKey extends StatelessWidget {
  /// Creates the key.
  ///
  /// [color] the line's colour.
  /// [label] what the line stands for.
  /// [dashed] whether the line is dashed.
  const new({
    required this.color,
    required this.label,
    this.dashed = false,
    super.key,
  });

  /// The line's colour.
  final Color color;

  /// What the line stands for.
  final String label;

  /// Whether the line is dashed.
  final bool dashed;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: .min,
    spacing: 5,
    children: [
      Row(
        spacing: 2,
        children: [
          for (var i = 0; i < (dashed ? 2 : 1); i++)
            Container(
              width: dashed ? 5 : 12,
              height: 3,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
      Text(label),
    ],
  );
}

/// The speeds of one or more servers over the recent past: download above
/// the axis, upload below it.
///
/// When a poll adds a point, the chart slides by one step in a short,
/// bounded motion and then rests; it draws nothing in between.
class SpeedChart extends StatefulWidget {
  /// Creates the chart.
  ///
  /// [histories] the servers' histories, summed.
  /// [span] how far back the chart reaches.
  /// [uploadLimit] the upload limit drawn as a dashed line, if any.
  /// [labels] whether the scale and the time axis are labelled.
  /// [scrub] whether touching or hovering shows the values at a moment.
  const new({
    required this.histories,
    this.span = const Duration(minutes: 2),
    this.uploadLimit,
    this.labels = true,
    this.scrub = false,
    super.key,
  });

  /// The servers' histories, summed.
  final List<SpeedHistory> histories;

  /// How far back the chart reaches.
  final Duration span;

  /// The upload limit drawn as a dashed line, if any.
  final int? uploadLimit;

  /// Whether the scale and the time axis are labelled.
  final bool labels;

  /// Whether touching or hovering shows the values at a moment.
  final bool scrub;

  @override
  State<SpeedChart> createState() => _SpeedChartState();
}

class _SpeedChartState extends State<SpeedChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slide = AnimationController(
    vsync: this,
    duration: Motion.chartPoint,
    value: 1,
  );
  late Listenable _source = Listenable.merge(widget.histories);
  late DateTime _from = _latest();
  late DateTime _to = _latest();
  double? _scrubX;

  @override
  void initState() {
    super.initState();
    _source.addListener(_onSample);
  }

  @override
  void didUpdateWidget(SpeedChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!const ListEquality<SpeedHistory>().equals(
      oldWidget.histories,
      widget.histories,
    )) {
      _source.removeListener(_onSample);
      _source = Listenable.merge(widget.histories)..addListener(_onSample);
      _from = _to = _latest();
    }
  }

  DateTime _latest() {
    final latest = widget.histories
        .map((history) => history.latest?.at)
        .nonNulls
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    return latest ?? DateTime.now();
  }

  void _onSample() {
    _from = _end;
    _to = _latest();
    if (motion(context, Motion.chartPoint) == Duration.zero) {
      _slide.value = 1;
      setState(() {});
    } else {
      _slide.forward(from: 0);
    }
  }

  DateTime get _end => _from.add((_to.difference(_from)) * _slide.value);

  @override
  void dispose() {
    _source.removeListener(_onSample);
    _slide.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = PeercatColors.of(context);
    final strings = AppLocalizations.of(context);
    final formats = Formats.of(context);
    final text = Theme.of(context).textTheme.bodySmall!
        .copyWith(fontSize: 11, color: colors.muted);
    final chart = AnimatedBuilder(
      animation: _slide,
      builder: (context, _) => CustomPaint(
        size: Size.infinite,
        painter: _ChartPainter(
          histories: widget.histories,
          end: _end,
          span: widget.span,
          uploadLimit: widget.uploadLimit,
          colors: colors,
          labels: widget.labels,
          labelStyle: text,
          formats: formats,
          scrubX: _scrubX,
        ),
      ),
    );
    final minutes = widget.span.inMinutes;
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        Expanded(
          child: widget.scrub
              ? MouseRegion(
                  onHover: (event) =>
                      setState(() => _scrubX = event.localPosition.dx),
                  onExit: (_) => setState(() => _scrubX = null),
                  child: GestureDetector(
                    onHorizontalDragUpdate: (details) =>
                        setState(() => _scrubX = details.localPosition.dx),
                    onHorizontalDragEnd: (_) => setState(() => _scrubX = null),
                    child: chart,
                  ),
                )
              : chart,
        ),
        if (widget.labels)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              mainAxisAlignment: .spaceBetween,
              children: [
                Text(_ago(strings, formats, minutes), style: text),
                if (minutes >= 2)
                  Text(_ago(strings, formats, minutes ~/ 2), style: text),
                Text(strings.chartNow, style: text),
              ],
            ),
          ),
      ],
    );
  }

  static String _ago(AppLocalizations strings, Formats formats, int minutes) =>
      minutes >= 120
      ? '−${formats.duration(Duration(minutes: minutes))}'
      : strings.chartMinutesAgo(minutes);
}

class _ChartPainter extends CustomPainter {
  const new({
    required this.histories,
    required this.end,
    required this.span,
    required this.uploadLimit,
    required this.colors,
    required this.labels,
    required this.labelStyle,
    required this.formats,
    required this.scrubX,
  });

  final List<SpeedHistory> histories;
  final DateTime end;
  final Duration span;
  final int? uploadLimit;
  final PeercatColors colors;
  final bool labels;
  final TextStyle labelStyle;
  final Formats formats;
  final double? scrubX;

  // The axis divides the height: download above, upload below.
  static const _axis = 0.74;

  @override
  void paint(Canvas canvas, Size size) {
    final from = end.subtract(span);
    final samples = _summed(from);
    final downMax = _niceCeiling(
      samples.fold(0, (peak, sample) => max(peak, sample.down)),
    );
    final upMax = _niceCeiling(
      max(
        samples.fold(0, (peak, sample) => max(peak, sample.up)),
        uploadLimit ?? 0,
      ),
    );
    final axisY = size.height * _axis;
    final band = size.height - axisY - 4;
    double x(DateTime at) =>
        size.width * at.difference(from).inMilliseconds / span.inMilliseconds;
    double downY(int value) => axisY - (axisY - 6) * value / downMax;
    double upY(int value) => axisY + band * value / upMax;

    final grid = Paint()
      ..color = colors.chartGrid
      ..strokeWidth = 1;
    for (final fraction in [0.0, 0.5]) {
      final y = 6 + (axisY - 6) * fraction;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    canvas.drawLine(Offset(0, axisY), Offset(size.width, axisY), grid);

    if (labels) {
      // Scale steps are round, so they read without a decimal.
      _label(
        canvas,
        formats.speed(downMax).replaceFirst(RegExp(r'[,.]0(?=\s)'), ''),
        Offset.zero,
      );
      _label(
        canvas,
        formats.megabytes(downMax ~/ 2),
        Offset(0, 6 + (axisY - 6) / 2),
      );
    }

    if (uploadLimit case final limit? when limit > 0) {
      final y = upY(limit);
      final dash = Paint()
        ..color = colors.up
        ..strokeWidth = 1.5;
      for (var dx = 0.0; dx < size.width; dx += 9) {
        canvas.drawLine(
          Offset(dx, y),
          Offset(min(dx + 5, size.width), y),
          dash,
        );
      }
    }

    if (samples.length < 2) return;
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    _series(
      canvas,
      [for (final s in samples) Offset(x(s.at), downY(s.down))],
      axisY,
      colors.down,
    );
    _series(
      canvas,
      [for (final s in samples) Offset(x(s.at), upY(s.up))],
      axisY,
      colors.up,
    );
    canvas.restore();

    final last = samples.last;
    for (final (point, color) in [
      (Offset(x(last.at), downY(last.down)), colors.down),
      (Offset(x(last.at), upY(last.up)), colors.up),
    ]) {
      canvas
        ..drawCircle(point, 4.5, Paint()..color = colors.surface)
        ..drawCircle(
          point,
          4.5,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
    }

    if (scrubX case final scrubX?) _scrub(canvas, size, samples, x, scrubX);
  }

  void _series(Canvas canvas, List<Offset> points, double axisY, Color color) {
    final line = Path()..addPolygon(points, false);
    final area = Path.from(line)
      ..lineTo(points.last.dx, axisY)
      ..lineTo(points.first.dx, axisY)
      ..close();
    final above = points.first.dy <= axisY;
    canvas
      ..drawPath(
        area,
        Paint()
          ..shader = LinearGradient(
            begin: above ? Alignment.topCenter : Alignment.bottomCenter,
            end: above ? Alignment.bottomCenter : Alignment.topCenter,
            colors: [
              color.withValues(alpha: 0.28),
              color.withValues(alpha: 0.02),
            ],
          ).createShader(area.getBounds()),
      )
      ..drawPath(
        line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeJoin = StrokeJoin.round,
      );
  }

  void _scrub(
    Canvas canvas,
    Size size,
    List<SpeedSample> samples,
    double Function(DateTime at) x,
    double scrubX,
  ) {
    final nearest = samples.reduce(
      (a, b) => (x(a.at) - scrubX).abs() < (x(b.at) - scrubX).abs() ? a : b,
    );
    final at = x(nearest.at);
    final dash = Paint()
      ..color = colors.ink2
      ..strokeWidth = 1;
    for (var dy = 0.0; dy < size.height; dy += 6) {
      canvas.drawLine(Offset(at, dy), Offset(at, dy + 3), dash);
    }
    final painter = TextPainter(
      text: TextSpan(
        text:
            '${formats.time(nearest.at)}\n'
            '↓${formats.speed(nearest.down)}\n↑${formats.speed(nearest.up)}',
        style: labelStyle.copyWith(
          color: colors.surface,
          fontWeight: FontWeight.w700,
          fontSize: 12,
          height: 1.35,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final box = Rect.fromLTWH(
      (at - painter.width / 2 - 8).clamp(0, size.width - painter.width - 16),
      0,
      painter.width + 16,
      painter.height + 10,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(Radii.tooltip)),
      Paint()..color = colors.ink,
    );
    painter
      ..paint(canvas, box.topLeft + const Offset(8, 5))
      ..dispose();
  }

  void _label(Canvas canvas, String text, Offset at) {
    TextPainter(
        text: TextSpan(text: text, style: labelStyle),
        textDirection: TextDirection.ltr,
      )
      ..layout()
      ..paint(canvas, at + const Offset(2, -1))
      ..dispose();
  }

  // Sums the servers' speeds at every moment any of them reported, holding
  // each server's last value in between.
  List<SpeedSample> _summed(DateTime from) {
    final series = [
      for (final history in histories)
        [
          ?history.at(from),
          ...history.since(from).where((s) => s.at.isAfter(from)),
        ],
    ];
    if (series.length == 1) return series.single;
    final moments = {
      for (final samples in series)
        for (final sample in samples) sample.at,
    }.toList()..sort();
    final positions = List.filled(series.length, -1);
    return [
      for (final moment in moments)
        () {
          var down = 0;
          var up = 0;
          for (final (index, samples) in series.indexed) {
            while (positions[index] + 1 < samples.length &&
                !samples[positions[index] + 1].at.isAfter(moment)) {
              positions[index]++;
            }
            if (positions[index] >= 0) {
              down += samples[positions[index]].down;
              up += samples[positions[index]].up;
            }
          }
          return (at: moment, down: down, up: up);
        }(),
    ];
  }

  /// Rounds a speed up to 1, 2 or 5 times a power of ten, at least 100 kB/s.
  static int _niceCeiling(int value) {
    final target = max(value, 100000);
    final power = pow(10, (log(target) / ln10).floor()).toInt();
    for (final step in [1, 2, 5, 10]) {
      if (step * power >= target) return step * power;
    }
    return 10 * power;
  }

  @override
  bool shouldRepaint(_ChartPainter oldDelegate) =>
      oldDelegate.end != end ||
      oldDelegate.span != span ||
      oldDelegate.uploadLimit != uploadLimit ||
      oldDelegate.colors != colors ||
      oldDelegate.scrubX != scrubX;
}
