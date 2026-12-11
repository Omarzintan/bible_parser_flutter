import 'dart:async';
import 'package:xml/xml_events.dart';

import 'base_parser.dart';
import '../book.dart';
import '../chapter.dart';
import '../verse.dart';
import '../text_segment.dart';
import '../footnote.dart';
import '../errors.dart';

/// Parser for the USFX Bible format.
class UsfxParser extends BaseParser {
  /// USFX book ID to canonical book name mapping.
  static const Map<String, String> _bookNames = {
    'GEN': 'Genesis',
    'EXO': 'Exodus',
    'LEV': 'Leviticus',
    'NUM': 'Numbers',
    'DEU': 'Deuteronomy',
    'JOS': 'Joshua',
    'JDG': 'Judges',
    'RUT': 'Ruth',
    '1SA': '1 Samuel',
    '2SA': '2 Samuel',
    '1KI': '1 Kings',
    '2KI': '2 Kings',
    '1CH': '1 Chronicles',
    '2CH': '2 Chronicles',
    'EZR': 'Ezra',
    'NEH': 'Nehemiah',
    'EST': 'Esther',
    'JOB': 'Job',
    'PSA': 'Psalms',
    'PRO': 'Proverbs',
    'ECC': 'Ecclesiastes',
    'SNG': 'Song of Solomon',
    'ISA': 'Isaiah',
    'JER': 'Jeremiah',
    'LAM': 'Lamentations',
    'EZK': 'Ezekiel',
    'DAN': 'Daniel',
    'HOS': 'Hosea',
    'JOL': 'Joel',
    'AMO': 'Amos',
    'OBA': 'Obadiah',
    'JON': 'Jonah',
    'MIC': 'Micah',
    'NAM': 'Nahum',
    'HAB': 'Habakkuk',
    'ZEP': 'Zephaniah',
    'HAG': 'Haggai',
    'ZEC': 'Zechariah',
    'MAL': 'Malachi',
    'MAT': 'Matthew',
    'MRK': 'Mark',
    'LUK': 'Luke',
    'JHN': 'John',
    'ACT': 'Acts',
    'ROM': 'Romans',
    '1CO': '1 Corinthians',
    '2CO': '2 Corinthians',
    'GAL': 'Galatians',
    'EPH': 'Ephesians',
    'PHP': 'Philippians',
    'COL': 'Colossians',
    '1TH': '1 Thessalonians',
    '2TH': '2 Thessalonians',
    '1TI': '1 Timothy',
    '2TI': '2 Timothy',
    'TIT': 'Titus',
    'PHM': 'Philemon',
    'HEB': 'Hebrews',
    'JAS': 'James',
    '1PE': '1 Peter',
    '2PE': '2 Peter',
    '1JN': '1 John',
    '2JN': '2 John',
    '3JN': '3 John',
    'JUD': 'Jude',
    'REV': 'Revelation',
  };

  static final _leadingWhitespace = RegExp(r'^\s+');
  static final _whitespaceRun = RegExp(r'\s+');
  static final _spaceBeforePunct = RegExp(r'''\s+([.,;:!?)\]]|”|’|»|›)''');
  static final _spaceAfterOpen = RegExp(r'([(\[“‘«‹„‚])\s+');
  static final _multiSpace = RegExp(r' {2,}');

  /// Creates a new USFX parser.
  UsfxParser(super.source);

  @override
  bool checkFormat(String content) {
    // Check for USFX format markers
    return content.contains('<usfx') || content.contains('<USFX');
  }

  @override
  Stream<Book> parseBooks() async* {
    final content = await getContent();

    // Current parsing state
    Book? currentBook;
    Chapter? currentChapter;
    int? currentVerseNum;
    // True when we are inside a <x> tag. These tags are used for
    // cross-references. We skip them for now.
    bool insideXTag = false;

    // Toc tracking
    bool insideTocTag = false;
    int currentTocLevel = 0;
    StringBuffer currentTocText = StringBuffer();

    // Footnote tracking
    bool insideFTag = false;
    String? currentFootnoteId;
    int footnoteCounter = 0;
    StringBuffer currentFootnoteText = StringBuffer();
    List<Footnote> currentFootnotes = [];

    // Segment tracking for red-letter support
    List<TextSegment> currentSegments = [];
    StringBuffer currentSegmentText = StringBuffer();
    StringBuffer currentVerseText = StringBuffer();
    Map<String, String>? currentAttributes;
    // True if the verse contains inline markup (<wj>, <add>, <f>) that
    // produced segments or footnotes.
    bool hasInlineMarkup = false;

    // Parse XML using events for memory efficiency
    try {
      final events = await parseEvents(content).toList();

      for (final event in events) {
        if (event is XmlStartElementEvent) {
          if (event.name == 'book') {
            // Find book ID from attributes
            String bookId = '';

            for (var attr in event.attributes) {
              if (attr.name == 'id') {
                bookId = attr.value.toLowerCase();
                break;
              }
            }

            // Skip if no book ID found
            if (bookId.isEmpty) continue;

            final bookNum = _getBookNum(bookId);
            final bookName = _getBookName(bookId.toUpperCase());

            currentBook = Book(
              id: bookId,
              num: bookNum,
              title: bookName,
            );
          } else if (event.name == 'toc' && currentBook != null) {
            insideTocTag = true;
            currentTocLevel = 0;
            currentTocText = StringBuffer();
            for (var attr in event.attributes) {
              if (attr.name == 'level') {
                currentTocLevel = int.tryParse(attr.value) ?? 0;
                break;
              }
            }
          } else if (event.name == 'c' && currentBook != null) {
            // Find chapter number from attributes
            String chapterNumStr = '1';

            for (var attr in event.attributes) {
              if (attr.name == 'id') {
                chapterNumStr = attr.value;
                break;
              }
            }

            final chapterNum = int.tryParse(chapterNumStr) ?? 1;

            // End of Chapter. Note: If chapter number is different from current
            // chapter number, that older chapter has ended. Add current chapter
            // to book
            if (currentChapter != null && chapterNum != currentChapter.num) {
              currentBook.addChapter(currentChapter);
              currentChapter = null;
            }
            currentChapter = Chapter(
              num: chapterNum,
              bookId: currentBook.id,
            );
          } else if (event.name == 'v' &&
              currentBook != null &&
              currentChapter != null) {
            // Find verse number from attributes
            String verseNumStr = '1';

            for (var attr in event.attributes) {
              if (attr.name == 'id') {
                verseNumStr = attr.value;
                break;
              }
            }

            final verseNum = int.tryParse(verseNumStr) ?? 1;

            // Reset segment and footnote tracking for new verse
            currentSegments = [];
            currentSegmentText = StringBuffer();
            currentVerseText = StringBuffer();
            currentAttributes = null;
            hasInlineMarkup = false;
            currentFootnotes = [];
            footnoteCounter = 0;

            // Verse text will be collected in the character events
            // This is just setting up the verse
            currentVerseNum = verseNum;
          }
          // Closing verses. Some versions use <ve/> instead of </v>
          else if (event.isSelfClosing &&
              event.name == 've' &&
              currentBook != null &&
              currentChapter != null &&
              currentVerseNum != null) {
            // Save any remaining segment text
            if (hasInlineMarkup) {
              _flushSegment(
                currentSegmentText,
                currentSegments,
                currentAttributes,
              );
            }

            // Create final verse with segments and footnotes if any were collected
            final finalVerse = Verse(
              num: currentVerseNum,
              chapterNum: currentChapter.num,
              text: _normalizeVerseText(currentVerseText.toString()),
              bookId: currentBook.id,
              segments: hasInlineMarkup && currentSegments.isNotEmpty
                  ? currentSegments
                  : null,
              footnotes: currentFootnotes.isNotEmpty
                  ? List.unmodifiable(currentFootnotes)
                  : null,
            );

            currentChapter.addVerse(finalVerse);
            currentVerseNum = null;
            currentSegments = [];
            currentFootnotes = [];
            footnoteCounter = 0;
            hasInlineMarkup = false;
          } else if (event.name == 'f' &&
              currentBook != null &&
              currentVerseNum != null) {
            // Start of footnote - save current segment, insert marker segment
            footnoteCounter++;
            currentFootnoteId = 'f$footnoteCounter';
            currentFootnoteText = StringBuffer();
            insideFTag = true;
            hasInlineMarkup = true;

            // Save any text before this footnote as a segment
            _flushSegment(
              currentSegmentText,
              currentSegments,
              currentAttributes,
            );

            // Insert a zero-width footnote marker segment
            currentSegments.add(TextSegment(
              text: '',
              attributes: {'footnote': currentFootnoteId},
            ));
          } else if (event.name == 'x' &&
              currentBook != null &&
              currentVerseNum != null) {
            // We are inside a cross-reference tag.
            insideXTag = true;
          } else if (event.name == 'wj' && currentVerseNum != null) {
            // Words of Jesus tag - save current segment and start new one
            _flushSegment(
              currentSegmentText,
              currentSegments,
              currentAttributes,
            );
            hasInlineMarkup = true;
            currentAttributes = {'speaker': 'Jesus'};
          } else if (event.name == 'add' && currentVerseNum != null) {
            // Added text tag - save current segment and start new one
            hasInlineMarkup = true;

            _flushSegment(
              currentSegmentText,
              currentSegments,
              currentAttributes,
            );

            // Add 'transChange' attribute to mark as added text
            Map<String, String> attrs = currentAttributes != null
                ? Map<String, String>.from(currentAttributes)
                : {};
            attrs['transChange'] = 'added';
            currentAttributes = attrs.isNotEmpty ? attrs : null;
          }
        } else if (event is XmlEndElementEvent) {
          if (event.name == 'book' && currentBook != null) {
            // Add the last chapter if it exists. Since we don't have end tags for chapters
            // we need to add the last chapter manually
            if (currentChapter != null) {
              currentBook.addChapter(currentChapter);
            }
            yield currentBook;
            currentBook = null;
            currentChapter = null;
          } else if (event.name == 'c' &&
              currentBook != null &&
              currentChapter != null) {
            currentBook.addChapter(currentChapter);
            currentChapter = null;
          } else if (event.name == 'v' &&
              currentBook != null &&
              currentChapter != null &&
              currentVerseNum != null) {
            // Save any remaining segment text
            if (hasInlineMarkup) {
              _flushSegment(
                currentSegmentText,
                currentSegments,
                currentAttributes,
              );
            }

            // Create final verse with segments if any were collected
            final finalVerse = Verse(
              num: currentVerseNum,
              chapterNum: currentChapter.num,
              text: _normalizeVerseText(currentVerseText.toString()),
              bookId: currentBook.id,
              segments: hasInlineMarkup && currentSegments.isNotEmpty
                  ? currentSegments
                  : null,
            );

            currentChapter.addVerse(finalVerse);
            currentVerseNum = null;
            currentSegments = [];
            hasInlineMarkup = false;
          } else if (event.name == 'f') {
            // End of footnote - save collected footnote content
            if (currentFootnoteId != null && currentFootnoteText.isNotEmpty) {
              final index = currentFootnotes.length + 1;
              currentFootnotes.add(Footnote(
                id: currentFootnoteId,
                marker: _footnoteMarker(index),
                content: currentFootnoteText.toString().trim(),
              ));
            }
            insideFTag = false;
            currentFootnoteId = null;
          } else if (event.name == 'toc' && currentBook != null) {
            final text = currentTocText.toString().trim();
            if (text.isNotEmpty) {
              if (currentTocLevel == 1)
                currentBook.longTitle = text;
              else if (currentTocLevel == 2)
                currentBook.shortTitle = text;
              else if (currentTocLevel == 3) currentBook.abbreviation = text;
            }
            insideTocTag = false;
            currentTocText = StringBuffer();
          } else if (event.name == 'x') {
            // End of cross-reference tag
            insideXTag = false;
          } else if (event.name == 'wj' && currentVerseNum != null) {
            // End of Words of Jesus tag - save current segment
            _flushSegment(
              currentSegmentText,
              currentSegments,
              currentAttributes,
            );
            currentAttributes = null;
          } else if (event.name == 'add' && currentVerseNum != null) {
            // End of added text tag - save current segment and reset transChange attribute
            _flushSegment(
              currentSegmentText,
              currentSegments,
              currentAttributes,
            );
            // Remove transChange attribute but keep other attributes (like speaker)
            if (currentAttributes?.containsKey('transChange') ?? false) {
              final attrs = Map<String, String>.from(currentAttributes ?? {});
              attrs.remove('transChange');
              currentAttributes = attrs.isNotEmpty ? attrs : null;
            }
          }
        } else if (event is XmlTextEvent &&
            insideTocTag &&
            currentBook != null) {
          final t = event.value.trim();
          if (t.isNotEmpty) {
            if (currentTocText.isNotEmpty) currentTocText.write(' ');
            currentTocText.write(t);
          }
        } else if (event is XmlTextEvent && currentVerseNum != null) {
          if (insideFTag) {
            final t = event.value.trim();
            if (t.isNotEmpty) {
              if (currentFootnoteText.isNotEmpty)
                currentFootnoteText.write(' ');
              currentFootnoteText.write(t);
            }
            continue;
          } else if (insideXTag) {
            continue;
          } else {
            _appendRawVerseText(
              event.value,
              currentVerseText,
              currentSegmentText,
            );
          }
        }
      }
    } catch (e, stackTrace) {
      throw BibleParserException('Error parsing books: $e\n$stackTrace');
    }
  }

  @override
  Stream<Verse> parseVerses() async* {
    final content = await getContent();

    // Current parsing state
    String? currentBookId;
    int? currentChapterNum;
    int? currentVerseNum;
    bool insideXTag = false;

    // Footnote tracking
    bool insideFTag = false;
    String? currentFootnoteId;
    int footnoteCounter = 0;
    StringBuffer currentFootnoteText = StringBuffer();
    List<Footnote> currentFootnotes = [];

    // Segment tracking for red-letter support
    List<TextSegment> currentSegments = [];
    StringBuffer currentSegmentText = StringBuffer();
    StringBuffer currentVerseText = StringBuffer();
    Map<String, String>? currentAttributes;
    bool hasInlineMarkup = false;

    try {
      final events = await parseEvents(content).toList();

      for (final event in events) {
        if (event is XmlStartElementEvent) {
          if (event.name == 'book') {
            String bookId = '';
            for (var attr in event.attributes) {
              if (attr.name == 'id') {
                bookId = attr.value.toLowerCase();
                break;
              }
            }
            if (bookId.isEmpty) continue;
            currentBookId = bookId;
          } else if (event.name == 'c' && currentBookId != null) {
            String chapterNumStr = '1';
            for (var attr in event.attributes) {
              if (attr.name == 'id') {
                chapterNumStr = attr.value;
                break;
              }
            }
            currentChapterNum = int.tryParse(chapterNumStr) ?? 1;
          } else if (event.name == 'v' &&
              currentBookId != null &&
              currentChapterNum != null) {
            String verseNumStr = '1';
            for (var attr in event.attributes) {
              if (attr.name == 'id') {
                verseNumStr = attr.value;
                break;
              }
            }
            final verseNum = int.tryParse(verseNumStr) ?? 1;

            // Reset segment and footnote tracking for new verse
            currentSegments = [];
            currentSegmentText = StringBuffer();
            currentVerseText = StringBuffer();
            currentAttributes = null;
            hasInlineMarkup = false;
            currentFootnotes = [];
            footnoteCounter = 0;

            currentVerseNum = verseNum;
          } else if (event.isSelfClosing &&
              event.name == 've' &&
              currentVerseNum != null) {
            // Save any remaining segment text
            if (hasInlineMarkup) {
              _flushSegment(
                currentSegmentText,
                currentSegments,
                currentAttributes,
              );
            }

            // Create final verse with segments and footnotes
            final finalVerse = Verse(
              num: currentVerseNum,
              chapterNum: currentChapterNum!,
              text: _normalizeVerseText(currentVerseText.toString()),
              bookId: currentBookId!,
              segments: hasInlineMarkup && currentSegments.isNotEmpty
                  ? currentSegments
                  : null,
              footnotes: currentFootnotes.isNotEmpty
                  ? List.unmodifiable(currentFootnotes)
                  : null,
            );

            yield finalVerse;
            currentVerseNum = null;
            currentSegments = [];
            currentFootnotes = [];
            footnoteCounter = 0;
            hasInlineMarkup = false;
          } else if (event.name == 'f' && currentVerseNum != null) {
            // Start of footnote - save current segment, insert marker segment
            footnoteCounter++;
            currentFootnoteId = 'f$footnoteCounter';
            currentFootnoteText = StringBuffer();
            insideFTag = true;
            hasInlineMarkup = true;

            _flushSegment(
              currentSegmentText,
              currentSegments,
              currentAttributes,
            );

            currentSegments.add(TextSegment(
              text: '',
              attributes: {'footnote': currentFootnoteId},
            ));
          } else if (event.name == 'x' && currentVerseNum != null) {
            insideXTag = true;
          } else if (event.name == 'wj' && currentVerseNum != null) {
            // Words of Jesus tag
            _flushSegment(
              currentSegmentText,
              currentSegments,
              currentAttributes,
            );
            hasInlineMarkup = true;
            currentAttributes = {'speaker': 'Jesus'};
          } else if (event.name == 'add' && currentVerseNum != null) {
            // Added text tag
            hasInlineMarkup = true;

            _flushSegment(
              currentSegmentText,
              currentSegments,
              currentAttributes,
            );

            // Add 'transChange' attribute to mark as added text
            Map<String, String> attrs = currentAttributes != null
                ? Map<String, String>.from(currentAttributes)
                : {};
            attrs['transChange'] = 'added';
            currentAttributes = attrs.isNotEmpty ? attrs : null;
          }
        } else if (event is XmlEndElementEvent) {
          if (event.name == 'v' && currentVerseNum != null) {
            // Save any remaining segment text
            if (hasInlineMarkup) {
              _flushSegment(
                currentSegmentText,
                currentSegments,
                currentAttributes,
              );
            }

            // Create final verse with segments and footnotes
            final finalVerse = Verse(
              num: currentVerseNum,
              chapterNum: currentChapterNum!,
              text: _normalizeVerseText(currentVerseText.toString()),
              bookId: currentBookId!,
              segments: hasInlineMarkup && currentSegments.isNotEmpty
                  ? currentSegments
                  : null,
              footnotes: currentFootnotes.isNotEmpty
                  ? List.unmodifiable(currentFootnotes)
                  : null,
            );

            yield finalVerse;
            currentVerseNum = null;
            currentSegments = [];
            currentFootnotes = [];
            footnoteCounter = 0;
            hasInlineMarkup = false;
          } else if (event.name == 'f') {
            if (currentFootnoteId != null && currentFootnoteText.isNotEmpty) {
              final index = currentFootnotes.length + 1;
              currentFootnotes.add(Footnote(
                id: currentFootnoteId,
                marker: _footnoteMarker(index),
                content: currentFootnoteText.toString().trim(),
              ));
            }
            insideFTag = false;
            currentFootnoteId = null;
          } else if (event.name == 'x') {
            insideXTag = false;
          } else if (event.name == 'wj' && currentVerseNum != null) {
            // End of Words of Jesus tag
            _flushSegment(
              currentSegmentText,
              currentSegments,
              currentAttributes,
            );
            currentAttributes = null;
          } else if (event.name == 'add' && currentVerseNum != null) {
            // End of added text tag - save current segment and reset transChange attribute
            _flushSegment(
              currentSegmentText,
              currentSegments,
              currentAttributes,
            );
            // Remove transChange attribute but keep other attributes (like speaker)
            if (currentAttributes?.containsKey('transChange') ?? false) {
              final attrs = Map<String, String>.from(currentAttributes ?? {});
              attrs.remove('transChange');
              currentAttributes = attrs.isNotEmpty ? attrs : null;
            }
          }
        } else if (event is XmlTextEvent && currentVerseNum != null) {
          if (insideFTag) {
            final t = event.value.trim();
            if (t.isNotEmpty) {
              if (currentFootnoteText.isNotEmpty)
                currentFootnoteText.write(' ');
              currentFootnoteText.write(t);
            }
            continue;
          } else if (insideXTag) {
            continue;
          } else {
            _appendRawVerseText(
              event.value,
              currentVerseText,
              currentSegmentText,
            );
          }
        }
      }
    } catch (e, stackTrace) {
      throw BibleParserException('Error parsing verses: $e\n$stackTrace');
    }
  }

  /// Returns a footnote marker symbol for the given 1-based index.
  String _footnoteMarker(int index) {
    const markers = ['¹', '²', '³', '⁴', '⁵', '⁶', '⁷', '⁸', '⁹'];
    if (index <= markers.length) return markers[index - 1];
    return '[$index]';
  }

  /// Appends a text event's raw value to both the verse text buffer and the
  /// current segment buffer, preserving whitespace from the XML so words
  /// wrapped in inline tags (e.g. <w>, <add>, <wj>) join punctuation correctly.
  static void _appendRawVerseText(
    String rawText,
    StringBuffer verseText,
    StringBuffer segmentText,
  ) {
    if (rawText.isEmpty) return;

    var text = rawText;
    if (verseText.isEmpty && segmentText.isEmpty) {
      // Remove leading whitespace at the very start of a verse
      text = text.replaceAll(_leadingWhitespace, '');
      if (text.isEmpty) return;
    }

    // Collapse all whitespace (including newlines) to a single space
    text = text.replaceAll(_whitespaceRun, ' ');

    segmentText.write(text);
    verseText.write(text);
  }

  /// Flushes the accumulated segment text into [segments] and clears the
  /// buffer. Whitespace-only content is discarded.
  static void _flushSegment(
    StringBuffer buffer,
    List<TextSegment> segments,
    Map<String, String>? attributes,
  ) {
    final text = _normalizeVerseText(buffer.toString());
    buffer.clear();
    if (text.isNotEmpty) {
      segments.add(TextSegment(text: text, attributes: attributes));
    }
  }

  /// Normalizes collected segment/verse text: trims edges and fixes spacing
  /// around quotes and punctuation introduced by inline word-level tags.
  static String _normalizeVerseText(String text) {
    if (text.isEmpty) return text;
    var result = text.trim();
    // Remove space before punctuation/close quotes
    result = result.replaceAll(_spaceBeforePunct, r'$1');
    // Remove space after opening quotes/parens
    result = result.replaceAll(_spaceAfterOpen, r'$1');
    // Collapse multiple spaces that remain
    result = result.replaceAll(_multiSpace, ' ');
    return result;
  }

  /// Gets the book number based on its ID.
  int _getBookNum(String bookId) {
    final upperBookId = bookId.toUpperCase();
    final keys = _bookNames.keys.toList();
    final index = keys.indexOf(upperBookId);
    return index >= 0 ? index + 1 : 0;
  }

  /// Gets the book name based on its ID.
  String _getBookName(String bookId) {
    return _bookNames[bookId] ?? 'Unknown';
  }

  /// Parses XML events from the content string.
  Stream<XmlEvent> parseEvents(String content) {
    try {
      final events = XmlEventDecoder().convert(content);
      return Stream.fromIterable(events);
    } catch (e) {
      // Handle XML parsing errors
      throw ParseError('Failed to parse XML content: $e');
    }
  }
}
