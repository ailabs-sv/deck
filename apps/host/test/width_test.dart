import 'package:deck_host/deck_config.dart';
import 'package:deck_protocol/deck_protocol.dart';
import 'package:deck_ui/deck_ui.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  const cpu = ShowWidget(WidgetKind.cpu);
  late DeckConfig config;
  late int id, block;

  setUp(() {
    config = deckOf(const [cpu]);
    id = config.buttons.single.id;
    block = config.blocks.single.id;
  });

  test('a widget takes the empty spots next to it, and gives them back', () {
    final wide = config.setWidth(id, 2)!;
    expect(wide.blocks.single.spans, [2, 0, 1, 1]);
    expect(wide.blocks.single.ownerOf(1), 0);
    expect(wide.pages.single.firstFreeSpot, (block: block, index: 2));
    expect(DeckConfig.fromJson(wide.toJson()).blocks.single.spans, [2, 0, 1, 1]);
    expect(wide.setWidth(id, 1)!.blocks.single.spans, [1, 1, 1, 1]);
    expect(wide.setWidth(id, 4)!.blocks.single.spans, [4, 0, 0, 0]);
    expect(layoutOf(wide, (_) => null).pages.single.blocks.single.spans, [2, 0, 1, 1]);
  });

  test('at the end of a row it moves over, and without room it does not', () {
    final last = config.moveButton(id, (block: block, index: 3));
    expect(last.setWidth(id, 2)!.spotOf(id), (block: block, index: 2));
    final beside = last.withButton(copy, (block: block, index: 2));
    expect(beside.setWidth(id, 2)!.spotOf(id), (block: block, index: 0));
    expect(beside.withButton(copy, (block: block, index: 0)).setWidth(id, 2), isNull);
  });

  test('a button put under it makes it smaller, never invalid', () {
    final crowded = config.setWidth(id, 3)!.withButton(copy, (block: block, index: 1));
    expect(crowded.blocks.single.spans, [1, 1, 1, 1]);
    expect(crowded.setWidth(crowded.buttonAt((block: block, index: 1))!.id, 1)!.spotOf(crowded.buttons.last.id),
        (block: block, index: 1));
    expect(config.setWidth(id, 2)!.updateButton(id, (b) => b.copyWith(action: copy)).blocks.single.spans, [1, 1, 1, 1],
        reason: 'only widgets');
  });

  test('it is drawn as wide as what it covers', () {
    final b = layoutOf(config.setWidth(id, 2)!, (_) => null).pages.single.blocks.single;
    final places = b.place(DeckGrid.spotsIn(b.shape, const Rect.fromLTWH(0, 0, 400, 90)));
    expect([for (final p in places) (p.index, p.size, p.rect.width)],
        [(0, BlockSize.wide, 200), (2, BlockSize.panel, 100), (3, BlockSize.panel, 100)]);
  });
}
