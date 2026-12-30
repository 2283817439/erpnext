import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 扫码取景框状态（借 LBXScan 状态机思路新写，见 docs/borrowing-map.md）。
enum ViewfinderState { starting, scanning, success, paused, failed }

/// 取景框样式预设：二维码近正方形、一维码宽扁框（借 LBXScan
/// whRatio 预设思路，按比例算尺寸，不写死像素）。
class ViewfinderStyle {
  const ViewfinderStyle({
    required this.aspectRatio,
    this.cornerColor = const Color(0xFF00C853),
    this.maskColor = const Color(0x80000000),
    this.cornerLength = 28,
    this.cornerWidth = 5,
  });

  final double aspectRatio;
  final Color cornerColor;
  final Color maskColor;
  final double cornerLength;
  final double cornerWidth;

  static const qr = ViewfinderStyle(aspectRatio: 1);
  static const barcode = ViewfinderStyle(aspectRatio: 2.2);
}

/// 取景框：框外半透明遮罩 + 四角粗角标 + 扫描线动画。
///
/// 注意：本壳当前扫码走 PDA 硬件广播/键盘楔子，相机预览未接入，
/// 取景框下是状态提示区而非相机画面——不伪造相机。接入相机插件后
/// 把预览 Widget 塞进 [child] 即可，框与动画不变。
class ScanViewfinder extends StatefulWidget {
  const ScanViewfinder({
    super.key,
    required this.state,
    this.style = ViewfinderStyle.qr,
    this.hint = '',
    this.child,
  });

  final ViewfinderState state;
  final ViewfinderStyle style;
  final String hint;
  final Widget? child;

  @override
  State<ScanViewfinder> createState() => _ScanViewfinderState();
}

class _ScanViewfinderState extends State<ScanViewfinder>
    with SingleTickerProviderStateMixin {
  late final AnimationController _line;

  @override
  void initState() {
    super.initState();
    // 扫描线约 2.4 秒一趟、来回扫（借 LBXScan 移动线节奏，略放慢防闪烁）
    _line = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    _syncAnimation();
  }

  @override
  void didUpdateWidget(ScanViewfinder old) {
    super.didUpdateWidget(old);
    _syncAnimation();
  }

  void _syncAnimation() {
    if (widget.state == ViewfinderState.scanning) {
      if (!_line.isAnimating) _line.repeat(reverse: true);
    } else {
      _line.stop();
    }
  }

  @override
  void dispose() {
    _line.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final frameW = math.min(maxW * 0.78, 420.0);
        final frameH = frameW / widget.style.aspectRatio;
        return SizedBox(
          height: frameH + 56,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: ColoredBox(color: widget.style.maskColor),
              ),
              if (widget.child != null)
                SizedBox(width: frameW, height: frameH, child: widget.child),
              SizedBox(
                width: frameW,
                height: frameH,
                child: AnimatedBuilder(
                  animation: _line,
                  builder: (context, _) => CustomPaint(
                    painter: _FramePainter(
                      style: widget.style,
                      state: widget.state,
                      lineT: _line.value,
                    ),
                  ),
                ),
              ),
              if (widget.state == ViewfinderState.starting)
                const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: Colors.white),
                    SizedBox(height: 8),
                    Text('扫码启动中…', style: TextStyle(color: Colors.white)),
                  ],
                ),
              if (widget.state == ViewfinderState.success)
                const Icon(Icons.check_circle,
                    color: Color(0xFF00C853), size: 56),
              Positioned(
                bottom: 6,
                left: 12,
                right: 12,
                child: Text(
                  widget.hint,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 15),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter({required this.style, required this.state, required this.lineT});

  final ViewfinderStyle style;
  final ViewfinderState state;
  final double lineT;

  @override
  void paint(Canvas canvas, Size size) {
    final corner = Paint()
      ..color = state == ViewfinderState.failed
          ? const Color(0xFFD32F2F)
          : style.cornerColor
      ..strokeWidth = style.cornerWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.square;
    final l = style.cornerLength;
    final w = size.width;
    final h = size.height;
    // 四角 L 形角标（压框线，戴手套/强光下易定位）
    final corners = <List<Offset>>[
      [Offset(0, l), const Offset(0, 0), Offset(l, 0)],
      [Offset(w - l, 0), Offset(w, 0), Offset(w, l)],
      [Offset(w, h - l), Offset(w, h), Offset(w - l, h)],
      [Offset(l, h), Offset(0, h), Offset(0, h - l)],
    ];
    for (final pts in corners) {
      canvas.drawPath(
        Path()
          ..moveTo(pts[0].dx, pts[0].dy)
          ..lineTo(pts[1].dx, pts[1].dy)
          ..lineTo(pts[2].dx, pts[2].dy),
        corner,
      );
    }
    if (state == ViewfinderState.scanning) {
      final y = 6 + (h - 12) * lineT;
      final linePaint = Paint()
        ..shader = LinearGradient(
          colors: [
            style.cornerColor.withOpacity(0),
            style.cornerColor,
            style.cornerColor.withOpacity(0),
          ],
        ).createShader(Rect.fromLTWH(8, y, w - 16, 3));
      canvas.drawRect(Rect.fromLTWH(8, y, w - 16, 3), linePaint);
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) =>
      old.lineT != lineT || old.state != state || old.style != style;
}
