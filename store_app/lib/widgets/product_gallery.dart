import 'package:flutter/material.dart';

import '../models/name_design.dart';
import '../models/product.dart';
import 'product_image.dart';

/// نسبة صورة المنتج بصفحته. مكان الاسم محسوب عليها، فالمعاينة تطلع نفسها بكل الشاشات.
const productImageRatio = 1.4;

/// الاسم فوق صورة المنتج، بالمكان واللون والحجم اللي حددهم المدير.
class NameOnImage extends StatelessWidget {
  final NameDesign design;
  final String text;
  final String font; // من nameFonts

  const NameOnImage({super.key, required this.design, required this.text, required this.font});

  @override
  Widget build(BuildContext context) {
    if (text.isEmpty) return const SizedBox.shrink();
    return FutureBuilder<void>(
      future: loadNameFont(font),
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) {
          // الاسم الطويل يصغر حتى ما يطلع برّه الصورة.
          final side = design.x < 0.5 ? design.x : 1 - design.x;
          final maxWidth = (box.maxWidth * side * 2).clamp(40.0, box.maxWidth);
          return Stack(clipBehavior: Clip.hardEdge, children: [
            Positioned(
              left: design.x * box.maxWidth,
              top: design.y * box.maxHeight,
              child: FractionalTranslation(
                translation: const Offset(-0.5, -0.5),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      text,
                      maxLines: 1,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontFamily: nameFonts[font],
                        fontSize: design.size * box.maxWidth,
                        color: Color(design.color),
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }
}

/// صور المنتج: تنسحب يمين ويسار، وعليها نقاط. الاسم اللي يكتبه الزبون يبين فوق الصورة الأولى.
class ProductGallery extends StatefulWidget {
  final Product product;
  final String nameText;
  final String nameFont;

  const ProductGallery({super.key, required this.product, this.nameText = '', this.nameFont = ''});

  @override
  State<ProductGallery> createState() => _ProductGalleryState();
}

class _ProductGalleryState extends State<ProductGallery> {
  final _controller = PageController();
  int _page = 0;

  @override
  void didUpdateWidget(ProductGallery old) {
    super.didUpdateWidget(old);
    // الزبون يكتب الاسم وهو على صورة ثانية: نرجعه للصورة اللي يبين عليها.
    final typed = widget.nameText != old.nameText || widget.nameFont != old.nameFont;
    if (typed && _page != 0 && _controller.hasClients) {
      _controller.animateToPage(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.product.allImages;
    final main = Stack(fit: StackFit.expand, children: [
      ProductImage(product: widget.product, iconSize: 120, hero: true),
      if (widget.product.nameDesign case final design?)
        NameOnImage(design: design, text: widget.nameText, font: widget.nameFont),
    ]);
    if (images.length < 2) return AspectRatio(aspectRatio: productImageRatio, child: main);
    return AspectRatio(
      aspectRatio: productImageRatio,
      child: Stack(children: [
        PageView.builder(
          controller: _controller,
          itemCount: images.length,
          onPageChanged: (i) => setState(() => _page = i),
          itemBuilder: (context, i) => i == 0
              ? main
              : NetImage(
                  url: images[i],
                  placeholder: ColoredBox(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    child: const Center(child: Icon(Icons.image_outlined, size: 48)),
                  ),
                ),
        ),
        Positioned(
          bottom: 10,
          left: 0,
          right: 0,
          child: Center(
            child: Semantics(
              label: 'صورة ${_page + 1} من ${images.length}',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(20)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  for (var i = 0; i < images.length; i++)
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == _page ? 16 : 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: i == _page ? Colors.white : Colors.white54,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
