import 'package:flutter_test/flutter_test.dart';
import 'package:bible_parser_flutter/src/parsers/usfx_parser.dart';

void main() {
  group('USFX whitespace and punctuation handling', () {
    test('no space after opening quote or before punctuation', () async {
      const xml = '''
<?xml version="1.0" encoding="utf-8"?>
<usfx>
  <book id="GEN">
    <c id="1" />
    <v id="5" />God <w s="H7121">called</w> <w s="H3117">the</w> light “<w s="H3117">day</w>,” <w s="H3117">and</w> <w s="H3117">the</w> <w s="H2822">darkness</w> <w s="H3117">He</w> <w s="H7121">called</w> “<w s="H3915">night</w>.”
    <ve />
  </book>
</usfx>
''';

      final parser = UsfxParser(xml);
      final verses = await parser.parseVerses().toList();

      expect(verses, hasLength(1));
      expect(
        verses[0].text,
        'God called the light “day,” and the darkness He called “night.”',
      );
    });

    test('punctuation after </w> stays attached to the word', () async {
      const xml = '''
<?xml version="1.0" encoding="utf-8"?>
<usfx>
  <book id="GEN">
    <c id="1" />
    <v id="2" />And the <w s="H0776">earth</w> <w s="H1961">was</w> without <w s="H8414">form</w>, and <w s="H0922">void</w>.
    <ve />
  </book>
</usfx>
''';

      final parser = UsfxParser(xml);
      final verses = await parser.parseVerses().toList();

      expect(verses[0].text, 'And the earth was without form, and void.');
    });

    test('adjacent <w> tags with no whitespace join without a space',
        () async {
      const xml = '''
<?xml version="1.0" encoding="utf-8"?>
<usfx>
  <book id="JHN">
    <c id="6" />
    <v id="35" />And Jesus said unto them, <wj>I am the bread of life: he that cometh to me shall never hunger; and he that believeth on me shall never thirst. But I said unto you, That ye also have seen me, and <w s="G3739">who</w><w s="G1437">soever</w> believeth.</wj>
    <ve />
  </book>
</usfx>
''';

      final parser = UsfxParser(xml);
      final verses = await parser.parseVerses().toList();

      expect(verses[0].text, contains('whosoever believeth'));
      expect(verses[0].text, isNot(contains('who soever')));
    });

    test('segments preserve punctuation spacing around <w> and footnotes',
        () async {
      const xml = '''
<?xml version="1.0" encoding="utf-8"?>
<usfx>
  <book id="GEN">
    <c id="1" />
    <v id="3" /><w s="H1961">And</w> God said, “<w s="H1961">Let</w> <w s="H1961">there</w> <w s="H1961">be</w> light,”
    <f caller="+"><fr>1:3</fr><ft>Cited in 2 Corinthians 4:6</ft></f> <w s="H1961">and</w> <w s="H1961">there</w> <w s="H1961">was</w> light.
    <ve />
  </book>
</usfx>
''';

      final parser = UsfxParser(xml);
      final verses = await parser.parseVerses().toList();
      final verse = verses[0];

      expect(
        verse.text,
        'And God said, “Let there be light,” and there was light.',
      );

      expect(verse.segments, isNotNull);
      // No whitespace-only or empty non-marker segments
      for (final seg in verse.segments!) {
        if (!seg.isFootnoteMarker) {
          expect(seg.text, isNotEmpty);
        }
      }
      expect(verse.segments![0].text, 'And God said, “Let there be light,”');
      expect(verse.segments!.last.text, 'and there was light.');
    });

    test('parseBooks produces the same normalized verse text', () async {
      const xml = '''
<?xml version="1.0" encoding="utf-8"?>
<usfx>
  <book id="GEN">
    <c id="1" />
    <v id="5" />God <w s="H7121">called</w> <w s="H3117">the</w> light “<w s="H3117">day</w>,” <w s="H3117">and</w> <w s="H3117">the</w> <w s="H2822">darkness</w> <w s="H3117">He</w> <w s="H7121">called</w> “<w s="H3915">night</w>.”
    <ve />
  </book>
</usfx>
''';

      final parser = UsfxParser(xml);
      final books = await parser.parseBooks().toList();

      expect(books, hasLength(1));
      expect(books[0].chapters, hasLength(1));
      expect(books[0].chapters[0].verses, hasLength(1));
      expect(
        books[0].chapters[0].verses[0].text,
        'God called the light “day,” and the darkness He called “night.”',
      );
    });

    test('trailing whitespace-only segment is not emitted', () async {
      const xml = '''
<?xml version="1.0" encoding="utf-8"?>
<usfx>
  <book id="JHN">
    <c id="14" />
    <v id="6"/>
    <wj>I am the way, the truth, and the life.</wj>
    <ve/>
  </book>
</usfx>
''';

      final parser = UsfxParser(xml);
      final verses = await parser.parseVerses().toList();

      expect(verses[0].segments, isNotNull);
      expect(verses[0].segments, hasLength(1));
      expect(verses[0].segments![0].isJesus, isTrue);
      expect(
        verses[0].segments![0].text,
        'I am the way, the truth, and the life.',
      );
    });
  });
}
