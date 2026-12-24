import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core.dart';

/// حركة التطبيق كلها من هنا: خفيفة وقصيرة ولا تؤخر أي ضغطة، وتتوقف لمن فعّل «تقليل الحركة» في جهازه.
bool still(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// ظهور متدرج: كل عنصر بعد الذي قبله بقليل. [seen] يمنع إعادة الحركة مع التحديث الدوري والتمرير،
/// فلا يتحرك بعدها إلا ما وصل جديداً.
class Appear extends StatefulWidget {
  const Appear({super.key, required this.child, this.index = 0, this.seen, this.id});
  final Widget child;
  final int index;
  final Set<Object>? seen;
  final Object? id;

  static List<Widget> all(List<Widget> children) => [for (var i = 0; i < children.length; i++) Appear(index: i, child: children[i])];

  @override
  State<Appear> createState() => _AppearState();
}

class _AppearState extends State<Appear> with SingleTickerProviderStateMixin {
  AnimationController? c;
  late final Animation<double> a;
  bool started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (started) return;
    started = true;
    final fresh = widget.seen == null || widget.seen!.add(widget.id ?? widget.index);
    if (!fresh || still(context)) return;
    // التأخير جزء من الحركة نفسها، بلا مؤقتات
    final wait = math.min(widget.index, 7) * 35, total = wait + 320;
    c = AnimationController(vsync: this, duration: Duration(milliseconds: total))..forward();
    a = CurvedAnimation(parent: c!, curve: Interval(wait / total, 1, curve: Curves.easeOutCubic));
  }

  @override
  void dispose() {
    c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => c == null
      ? widget.child
      : AnimatedBuilder(
          animation: a,
          child: widget.child,
          builder: (_, child) => Opacity(opacity: a.value, child: Transform.translate(offset: Offset(0, 16 * (1 - a.value)), child: child)),
        );
}

/// ينكمش قليلاً تحت الإصبع. لا يلتقط الضغطة: الزر داخله يبقى كما هو.
class Press extends StatefulWidget {
  const Press({super.key, required this.child, this.enabled = true});
  final Widget child;
  final bool enabled;
  @override
  State<Press> createState() => _PressState();
}

class _PressState extends State<Press> {
  bool down = false;
  void set(bool v) {
    if (down != v && mounted) setState(() => down = v);
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: widget.enabled ? (_) => set(true) : null,
        onPointerUp: (_) => set(false),
        onPointerCancel: (_) => set(false),
        child: AnimatedScale(scale: down && !still(context) ? .96 : 1, duration: const Duration(milliseconds: 110), curve: Curves.easeOut, child: widget.child),
      );
}

/// رقم يعدّ من قيمته السابقة إلى الجديدة، وينتهي بالقيمة نفسها دون تقريب.
class CountUp extends StatelessWidget {
  const CountUp(this.value, {super.key, required this.format, this.style});
  final num value;
  final String Function(num) format;
  final TextStyle? style;
  @override
  Widget build(BuildContext context) => still(context)
      ? Text(format(value), style: style)
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: value.toDouble()),
          duration: const Duration(milliseconds: 700),
          curve: Curves.easeOutCubic,
          builder: (_, v, _) => Text(format(v == value ? value : v.round()), style: style),
        );
}

/// ينبض مرة كلما تغيّرت [value]، مثل عدد الشارة وحالة الطلب.
class Bump extends StatefulWidget {
  const Bump({super.key, required this.value, required this.child, this.swing = false});
  final Object? value;
  final Widget child;

  /// اهتزاز جرس بدل النبض
  final bool swing;
  @override
  State<Bump> createState() => _BumpState();
}

class _BumpState extends State<Bump> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: Duration(milliseconds: widget.swing ? 900 : 380));

  @override
  void didUpdateWidget(Bump old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value && !still(context)) c.forward(from: 0);
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: c,
        child: widget.child,
        builder: (_, child) => widget.swing
            ? Transform.rotate(angle: bell(c.value), alignment: Alignment.topCenter, child: child)
            : Transform.scale(scale: 1 + .22 * math.sin(c.value * math.pi), child: child),
      );
}

double bell(double v) => .35 * math.sin(v * math.pi * 6) * (1 - v);

/// جرس يهتز ما دامت الشاشة مفتوحة (شاشة «طلب جديد»).
class RingingBell extends StatefulWidget {
  const RingingBell({super.key, required this.size});
  final double size;
  @override
  State<RingingBell> createState() => _RingingBellState();
}

class _RingingBellState extends State<RingingBell> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (still(context)) {
      c.value = 1;
    } else if (!c.isAnimating) {
      c.repeat();
    }
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: AnimatedBuilder(
          animation: c,
          child: Icon(Icons.notifications_active, color: const Color(0xFFFBBF24), size: widget.size),
          builder: (_, child) => Transform.rotate(angle: bell(math.min(1, c.value * 1.6)), alignment: Alignment.topCenter, child: child),
        ),
      );
}

/// صفوف لامعة مكان المحتوى حتى يصل، مع النص لقارئ الشاشة.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.rows = 6});
  final int rows;
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!still(context) && !c.isAnimating) c.repeat();
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  Widget bar(double width, double height) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          gradient: LinearGradient(
            begin: Alignment(-3 + 4 * c.value, 0),
            end: Alignment(-1 + 4 * c.value, 0),
            colors: const [Color(0xFFE8ECF1), Color(0xFFF6F8FA), Color(0xFFE8ECF1)],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Semantics(
        label: t('جاري التحميل…'),
        child: AnimatedBuilder(
          animation: c,
          builder: (_, _) => Column(children: [
            for (var i = 0; i < widget.rows; i++)
              Container(
                color: C.card,
                margin: const EdgeInsets.only(bottom: 1),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [bar(i.isEven ? 150 : 120, 14), const SizedBox(height: 8), bar(i.isEven ? 100 : 130, 11)]),
                  Column(crossAxisAlignment: CrossAxisAlignment.end, children: [bar(64, 14), const SizedBox(height: 8), bar(48, 11)]),
                ]),
              ),
          ]),
        ),
      );
}

/// تبويب يدخل بنعومة حين يُختار، ويبقى محفوظاً كما هو.
class TabEnter extends StatelessWidget {
  const TabEnter({super.key, required this.active, required this.child});
  final bool active;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final ms = active && !still(context) ? 240 : 0;
    return AnimatedSlide(
      offset: active ? Offset.zero : const Offset(0, .02),
      duration: Duration(milliseconds: ms),
      curve: Curves.easeOutCubic,
      child: AnimatedOpacity(opacity: active ? 1 : 0, duration: Duration(milliseconds: ms), child: child),
    );
  }
}

/// دائرة خضراء تُرسم فيها علامة الصح.
class DoneMark extends StatefulWidget {
  const DoneMark({super.key, this.size = 64, this.onEnd});
  final double size;
  final VoidCallback? onEnd;
  @override
  State<DoneMark> createState() => _DoneMarkState();
}

class _DoneMarkState extends State<DoneMark> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(milliseconds: 650))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) widget.onEnd?.call();
    });

  @override
  void initState() {
    super.initState();
    c.forward();
  }

  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: c,
        builder: (_, _) => Transform.scale(
          scale: Curves.easeOutBack.transform(math.min(1, c.value * 2)),
          child: CustomPaint(size: Size.square(widget.size), painter: _Check(Curves.easeOut.transform(math.max(0, c.value * 2 - 1)))),
        ),
      );
}

class _Check extends CustomPainter {
  _Check(this.p);
  final double p;
  @override
  void paint(Canvas canvas, Size s) {
    canvas.drawCircle(s.center(Offset.zero), s.width / 2, Paint()..color = C.primary);
    if (p == 0) return;
    final path = Path()
      ..moveTo(s.width * .28, s.height * .52)
      ..lineTo(s.width * .44, s.height * .67)
      ..lineTo(s.width * .73, s.height * .36);
    final line = path.computeMetrics().first;
    canvas.drawPath(
        line.extractPath(0, line.length * p),
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = s.width * .09
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_Check old) => old.p != p;
}

/// رسالة نجاح بعلامة الصح المتحركة.
Future<void> success(BuildContext context, [String? message]) {
  HapticFeedback.mediumImpact();
  return showDialog(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Center(heightFactor: 1, child: DoneMark()),
      title: Text(t('تم'), textAlign: TextAlign.center),
      content: message == null ? null : Text(message, textAlign: TextAlign.center),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(MaterialLocalizations.of(c).okButtonLabel))],
    ),
  );
}

/// علامة صح تمر فوق الشاشة وتختفي وحدها ولا تمنع الضغط، مثل قبول طلب من شاشة التنبيه.
void flashDone(NavigatorState nav) {
  HapticFeedback.mediumImpact();
  final overlay = nav.overlay;
  if (overlay == null) return;
  late final OverlayEntry entry;
  entry = OverlayEntry(builder: (_) => IgnorePointer(child: Center(child: DoneMark(size: 96, onEnd: () => entry.remove()))));
  overlay.insert(entry);
}
