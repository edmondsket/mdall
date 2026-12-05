import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:archive/archive.dart';
import 'package:better_networking/better_networking.dart' as bn;
import 'package:curl_parser/curl_parser.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:json_explorer/json_explorer.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:minio/io.dart';
import 'package:minio/minio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';
import 'package:xml/xml.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MdAllApp());
}

const _ink = Color(0xFF202124);
const _ink2 = Color(0xFF2A2B2A);
const _paper = Color(0xFFFBFBF9);
const _paper2 = Color(0xFFFFFFFF);
const _line = Color(0xFFECEAE4);
const _sage = Color(0xFF2D5A3D);
const _accentSoft = Color(0xFFE8F0EC);
const _surfaceHover = Color(0xFFF5F5F3);
const _rust = Color(0xFF9D4B3F);
const double _editorContentInsetDesktop = 18;
const double _editorContentInsetCompact = 16;
const _defaultAiBaseUrl = String.fromEnvironment('MDALL_AI_BASE_URL');
const _defaultAiModel = String.fromEnvironment('MDALL_AI_MODEL');
const _defaultAiKey = String.fromEnvironment('MDALL_AI_KEY');
const _defaultS3Endpoint = String.fromEnvironment('MDALL_S3_ENDPOINT');
const _defaultS3Bucket = String.fromEnvironment('MDALL_S3_BUCKET');
const _defaultS3AccessKey = String.fromEnvironment('MDALL_S3_ACCESS_KEY');
const _defaultS3SecretKey = String.fromEnvironment('MDALL_S3_SECRET_KEY');
const _defaultS3Region = String.fromEnvironment('MDALL_S3_REGION');
const _defaultS3PublicBase = String.fromEnvironment('MDALL_S3_PUBLIC_BASE');
const _processTextChannel = MethodChannel('mdall/process_text');
const _clipboardChannel = MethodChannel('mdall/clipboard');
const maxLoadedVaultNotes = 500;
const defaultNotePathPattern = '{folder}/{date}-{title}.md';
const double responsiveThreeColumnBreakpoint = 1180;
const double mobileListDetailBreakpoint = 720;

class MdAllApp extends StatelessWidget {
  const MdAllApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'mdAll',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: _paper,
        colorScheme: ColorScheme.fromSeed(
          seedColor: _sage,
          brightness: Brightness.light,
          surface: _paper2,
          primary: _ink,
        ),
        fontFamily: defaultTargetPlatform == TargetPlatform.android
            ? null
            : '.AppleSystemUIFont',
        textTheme: const TextTheme(
          headlineLarge: TextStyle(
            fontSize: 34,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
          headlineMedium: TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w800,
            letterSpacing: 0,
          ),
          titleLarge: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
          ),
          titleMedium: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: 0,
          ),
          bodyMedium: TextStyle(fontSize: 14, height: 1.45, letterSpacing: 0),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: _paper2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: const BorderSide(color: _line),
          ),
        ),
      ),
      home: const MdAllHome(),
    );
  }
}

enum MdSection { inbox, editor, apiStudio, settings }

enum SettingsSection {
  vault,
  s3,
  ai,
  workflow,
  privacy,
  sync,
  logs,
  importExport,
}

enum InboxNoteAction {
  multiSelect,
  copyMarkdown,
  copyPath,
  copySource,
  share,
  archive,
  delete,
}

enum InboxSelectionIntent { replace, toggle, extend }

enum InboxStatusFilter { all, pending, processing, saved }

class InboxFilter {
  const InboxFilter({
    this.status = InboxStatusFilter.all,
    this.source = '',
    this.folder = '',
    this.tag = '',
    this.todayOnly = false,
    this.starredOnly = false,
  });

  final InboxStatusFilter status;
  final String source;
  final String folder;
  final String tag;
  final bool todayOnly;
  final bool starredOnly;

  bool get isDefault =>
      status == InboxStatusFilter.all &&
      source.trim().isEmpty &&
      folder.trim().isEmpty &&
      tag.trim().isEmpty &&
      !todayOnly &&
      !starredOnly;

  InboxFilter copyWith({
    InboxStatusFilter? status,
    String? source,
    String? folder,
    String? tag,
    bool? todayOnly,
    bool? starredOnly,
  }) {
    return InboxFilter(
      status: status ?? this.status,
      source: source ?? this.source,
      folder: folder ?? this.folder,
      tag: tag ?? this.tag,
      todayOnly: todayOnly ?? this.todayOnly,
      starredOnly: starredOnly ?? this.starredOnly,
    );
  }
}

class CaptureItem {
  CaptureItem({
    required this.id,
    required this.title,
    required this.source,
    required this.summary,
    required this.markdown,
    required this.tags,
    required this.attachments,
    required this.path,
    required this.createdAt,
    this.status = '已保存',
  });

  final String id;
  final String title;
  final String source;
  final String summary;
  final String markdown;
  final List<String> tags;
  final List<String> attachments;
  final String path;
  final DateTime createdAt;
  final String status;
}

class NoteMetadata {
  const NoteMetadata({
    required this.title,
    required this.author,
    required this.sourceUrl,
    required this.platform,
    required this.folder,
    required this.summary,
    required this.tags,
    required this.attachments,
    required this.createdAt,
  });

  final String title;
  final String author;
  final String sourceUrl;
  final String platform;
  final String folder;
  final String summary;
  final List<String> tags;
  final List<String> attachments;
  final DateTime? createdAt;
}

class ImageOcrResult {
  const ImageOcrResult({
    required this.imageUrl,
    required this.text,
    this.title = '',
  });

  final String imageUrl;
  final String text;
  final String title;
}

class MediaTranscriptionResult {
  const MediaTranscriptionResult({
    required this.mediaUrl,
    required this.text,
    required this.inputKind,
    this.title = '',
  });

  final String mediaUrl;
  final String text;
  final String inputKind;
  final String title;
}

enum ProcessingTaskStatus { queued, running, succeeded, failed }

enum CapturedMediaTextPolicy { auto, ask, linksOnly }

enum CapturePreflightChoice { cancel, process, saveOnly }

enum _DuplicateCaptureChoice { cancel, saveCopy, openExisting }

class _CapturedMediaTextSelection {
  const _CapturedMediaTextSelection({
    required this.images,
    required this.audio,
    required this.videos,
  });

  const _CapturedMediaTextSelection.none()
    : images = false,
      audio = false,
      videos = false;

  final bool images;
  final bool audio;
  final bool videos;

  bool get anySelected => images || audio || videos;
}

class ProcessingTask {
  ProcessingTask({
    required this.id,
    required this.label,
    required this.kind,
    required this.createdAt,
    this.payload = '',
    this.filePaths = const [],
    this.status = ProcessingTaskStatus.queued,
    this.error,
    this.completedAt,
  });

  final String id;
  final String label;
  final String kind;
  final String payload;
  final List<String> filePaths;
  final ProcessingTaskStatus status;
  final String? error;
  final DateTime createdAt;
  final DateTime? completedAt;

  ProcessingTask copyWith({
    ProcessingTaskStatus? status,
    String? error,
    DateTime? completedAt,
  }) {
    return ProcessingTask(
      id: id,
      label: label,
      kind: kind,
      payload: payload,
      filePaths: filePaths,
      status: status ?? this.status,
      error: error,
      createdAt: createdAt,
      completedAt: completedAt ?? this.completedAt,
    );
  }
}

class TaskDetailLine {
  const TaskDetailLine(this.key, this.value, {this.warning = false});

  final String key;
  final String value;
  final bool warning;
}

class _QueuedProcessingTask {
  const _QueuedProcessingTask({
    required this.task,
    required this.action,
    required this.completer,
  });

  final ProcessingTask task;
  final Future<void> Function() action;
  final Completer<void> completer;
}

class ApiTemplate {
  ApiTemplate({
    required this.name,
    required this.endpoint,
    required this.description,
    required this.fields,
    required this.successRule,
    required this.platform,
    this.method = 'GET',
    this.headers = const {},
    this.queryParams = const {},
    this.bodyTemplate = '',
    this.inputKinds = const {'link'},
  });

  final String name;
  final String endpoint;
  final String description;
  final Map<String, String> fields;
  final String successRule;
  final String platform;
  final String method;
  final Map<String, String> headers;
  final Map<String, String> queryParams;
  final String bodyTemplate;
  final Set<String> inputKinds;
}

enum AiEnhancementSource { remoteAi, localFallback }

String aiEnhancementSourceLabel(AiEnhancementSource source) {
  switch (source) {
    case AiEnhancementSource.remoteAi:
      return '远程 AI';
    case AiEnhancementSource.localFallback:
      return '本地兜底';
  }
}

class AiEnhancement {
  const AiEnhancement({
    required this.summary,
    required this.tags,
    this.title = '',
    this.category = '',
    this.source = AiEnhancementSource.localFallback,
    this.diagnostic = '',
  });

  final String title;
  final String summary;
  final List<String> tags;
  final String category;
  final AiEnhancementSource source;
  final String diagnostic;
}

class PendingAiReview {
  const PendingAiReview({
    required this.notePath,
    required this.enhancement,
    required this.fallbackTitle,
    required this.fallbackTags,
  });

  final String notePath;
  final AiEnhancement enhancement;
  final String fallbackTitle;
  final List<String> fallbackTags;
}

bool aiProviderConfigReady({
  required String baseUrl,
  required String model,
  required String key,
}) =>
    baseUrl.trim().isNotEmpty &&
    model.trim().isNotEmpty &&
    key.trim().isNotEmpty;

Uri openAiCompatibleChatCompletionsUri(String baseUrl) {
  final clean = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
  final base = Uri.parse(clean);
  final segments = [
    ...base.pathSegments.where((segment) => segment.isNotEmpty),
    'chat',
    'completions',
  ];
  return base.replace(pathSegments: segments);
}

String aiProviderLocalFallbackNotice() => 'AI Provider 未配置，当前使用本地摘要和标签兜底';

String aiProviderRemoteSuccessNotice(AiEnhancement result) {
  final tagText = result.tags.isEmpty ? '未返回标签' : result.tags.join('、');
  return 'AI Provider 连通成功：${result.summary} · 标签：$tagText';
}

String aiProviderRemoteFailureNotice(Object error) =>
    'AI Provider 测试未通过：$error';

String aiEnhancementReadyNotice(AiEnhancement result) {
  if (result.source == AiEnhancementSource.remoteAi) {
    return '远程 AI 整理结果待确认';
  }
  if (result.diagnostic.trim().isNotEmpty) {
    return '远程 AI 不可用，已用本地摘要兜底：${result.diagnostic}';
  }
  return 'AI Provider 未配置，已用本地摘要兜底';
}

List<String> missingS3ConfigFields({
  required String endpoint,
  required String bucket,
  required String accessKey,
  required String secretKey,
}) {
  final missing = <String>[];
  if (endpoint.trim().isEmpty) missing.add('Endpoint');
  if (bucket.trim().isEmpty) missing.add('Bucket');
  if (accessKey.trim().isEmpty) missing.add('Access Key');
  if (secretKey.trim().isEmpty) missing.add('Secret Key');
  return missing;
}

bool s3ConfigReady({
  required String endpoint,
  required String bucket,
  required String accessKey,
  required String secretKey,
}) => missingS3ConfigFields(
  endpoint: endpoint,
  bucket: bucket,
  accessKey: accessKey,
  secretKey: secretKey,
).isEmpty;

String s3LocalFallbackNotice(List<String> missingFields) {
  final fields = missingFields.isEmpty ? 'S3 配置' : missingFields.join('、');
  return '$fields 未填写，附件会先保存在本地 Vault，并在 Markdown 中使用本地链接';
}

String s3RemoteSuccessNotice(String url) => 'S3 上传测试成功，远程链接已复制：$url';

String s3RemoteFailureNotice(Object error) =>
    'S3 上传测试未通过：$error；附件仍会保存在本地 Vault';

String editorNoNoteSelectedNotice(String action) =>
    '请先打开一篇笔记，再$action Markdown';

class ApiTestResult {
  const ApiTestResult({
    required this.ok,
    required this.message,
    required this.mapped,
    required this.previewJson,
    this.suggestedFields = const {},
  });

  final bool ok;
  final String message;
  final Map<String, String> mapped;
  final String previewJson;
  final Map<String, String> suggestedFields;
}

class MarkdownInsertCommand {
  const MarkdownInsertCommand({
    required this.before,
    required this.after,
    this.placeholder = '',
    this.selectionStartOffset,
    this.selectionEndOffset,
  });

  final String before;
  final String after;
  final String placeholder;
  final int? selectionStartOffset;
  final int? selectionEndOffset;
}

Map<String, dynamic>? appFlowyInlineAttributesForCommand(
  MarkdownInsertCommand command,
) {
  if (command.before == '**' && command.after == '**') {
    return {af.BuiltInAttributeKey.bold: true};
  }
  if (command.before == '*' && command.after == '*') {
    return {af.BuiltInAttributeKey.italic: true};
  }
  if (command.before == '[' && command.after.startsWith('](')) {
    final match = RegExp(r'\]\((.*)\)').firstMatch(command.after);
    final href = match?.group(1)?.trim();
    return {
      af.BuiltInAttributeKey.href: href?.isNotEmpty == true ? href : 'https://',
    };
  }
  return null;
}

bool isParagraphToolbarCommand(MarkdownInsertCommand command) =>
    command.before.isEmpty &&
    command.after.isEmpty &&
    command.placeholder == '正文';

String? appFlowyBlockTypeForCommand(MarkdownInsertCommand command) {
  if (isParagraphToolbarCommand(command)) {
    return af.ParagraphBlockKeys.type;
  }
  if (command.before == '## ' && command.after.isEmpty) {
    return af.HeadingBlockKeys.type;
  }
  if (command.before == '- ' && command.after.isEmpty) {
    return af.BulletedListBlockKeys.type;
  }
  if (command.before == '- [ ] ' && command.after.isEmpty) {
    return af.TodoListBlockKeys.type;
  }
  if (command.before == '> ' && command.after.isEmpty) {
    return af.QuoteBlockKeys.type;
  }
  return null;
}

Map<String, dynamic> appFlowyBlockAttributesForCommand({
  required MarkdownInsertCommand command,
  required af.Node node,
}) {
  final delta = (node.delta ?? af.Delta()).toJson();
  if (isParagraphToolbarCommand(command)) {
    return {af.ParagraphBlockKeys.delta: delta};
  }
  if (command.before == '## ' && command.after.isEmpty) {
    return {af.HeadingBlockKeys.level: 2, af.ParagraphBlockKeys.delta: delta};
  }
  if (command.before == '- [ ] ' && command.after.isEmpty) {
    return {
      af.TodoListBlockKeys.checked: false,
      af.ParagraphBlockKeys.delta: delta,
    };
  }
  if (command.before == '- ' && command.after.isEmpty) {
    return {af.ParagraphBlockKeys.delta: delta};
  }
  if (command.before == '> ' && command.after.isEmpty) {
    return {af.ParagraphBlockKeys.delta: delta};
  }
  return node.attributes;
}

enum MarkdownVisualBlockKind {
  heading,
  paragraph,
  list,
  quote,
  code,
  table,
  image,
  horizontalRule,
}

class MarkdownVisualBlock {
  const MarkdownVisualBlock({
    required this.kind,
    required this.markdown,
    required this.start,
    required this.end,
    this.headingLevel = 0,
  });

  final MarkdownVisualBlockKind kind;
  final String markdown;
  final int start;
  final int end;
  final int headingLevel;
}

class MarkdownTableModel {
  const MarkdownTableModel({required this.rows});

  final List<List<String>> rows;

  int get columnCount =>
      rows.fold<int>(0, (max, row) => row.length > max ? row.length : max);
}

class MarkdownTaskListItem {
  const MarkdownTaskListItem({
    required this.prefix,
    required this.text,
    required this.checked,
  });

  final String prefix;
  final String text;
  final bool checked;

  String toMarkdown({bool? checkedOverride}) {
    final marker = (checkedOverride ?? checked) ? 'x' : ' ';
    return '$prefix[$marker] $text';
  }
}

class MarkdownListModel {
  const MarkdownListModel({required this.ordered, required this.items});

  final bool ordered;
  final List<String> items;

  String toMarkdown() {
    final cleanItems = items
        .map((item) => item.replaceAll(RegExp(r'\s+'), ' ').trim())
        .where((item) => item.isNotEmpty)
        .toList();
    final safeItems = cleanItems.isEmpty ? ['列表项'] : cleanItems;
    return [
      for (var index = 0; index < safeItems.length; index += 1)
        ordered ? '${index + 1}. ${safeItems[index]}' : '- ${safeItems[index]}',
    ].join('\n');
  }
}

class MarkdownHeadingModel {
  const MarkdownHeadingModel({required this.level, required this.text});

  final int level;
  final String text;

  String toMarkdown() {
    final safeLevel = level.clamp(1, 6).toInt();
    final cleanText = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    return '${'#' * safeLevel} ${cleanText.isEmpty ? '标题' : cleanText}';
  }
}

class MarkdownQuoteModel {
  const MarkdownQuoteModel({required this.text});

  final String text;

  String toMarkdown() {
    final lines = text.split(RegExp(r'\r?\n'));
    if (lines.every((line) => line.trim().isEmpty)) return '> 引用';
    return lines.map((line) => '> ${line.trimRight()}').join('\n');
  }
}

class MarkdownCodeBlockModel {
  const MarkdownCodeBlockModel({required this.language, required this.code});

  final String language;
  final String code;

  String toMarkdown() {
    final cleanLanguage = language.replaceAll(RegExp(r'\s+'), '').trim();
    return '```$cleanLanguage\n${code.trimRight()}\n```';
  }
}

class MarkdownImageModel {
  const MarkdownImageModel({required this.url, this.alt = ''});

  final String url;
  final String alt;

  String toMarkdown() {
    final safeAlt = alt.replaceAll(']', r'\]').trim();
    final safeUrl = url.trim();
    return '![$safeAlt]($safeUrl)';
  }
}

class MarkdownInlineEditingController extends TextEditingController {
  MarkdownInlineEditingController({super.text});

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    return buildMarkdownInlineTextSpan(text, style ?? const TextStyle());
  }
}

TextEditingValue applyMarkdownInsertCommand(
  TextEditingValue value,
  MarkdownInsertCommand command,
) {
  final text = value.text;
  final selection = value.selection.isValid
      ? value.selection
      : TextSelection.collapsed(offset: text.length);
  final start = math.min(selection.start, selection.end);
  final end = math.max(selection.start, selection.end);
  final selected = text.substring(start, end);
  final body = selected.isEmpty ? command.placeholder : selected;
  final replacement = '${command.before}$body${command.after}';
  final nextText = text.replaceRange(start, end, replacement);
  final relativeStart = selected.isEmpty
      ? command.selectionStartOffset ?? command.before.length + body.length
      : replacement.length;
  final relativeEnd = selected.isEmpty
      ? command.selectionEndOffset ?? relativeStart
      : replacement.length;
  return TextEditingValue(
    text: nextText,
    selection: TextSelection(
      baseOffset: (start + relativeStart).clamp(0, nextText.length).toInt(),
      extentOffset: (start + relativeEnd).clamp(0, nextText.length).toInt(),
    ),
  );
}

void applyInlineMarkdownCommand({
  required TextEditingController controller,
  required MarkdownInsertCommand command,
  required ValueChanged<String> onChanged,
}) {
  controller.value = applyMarkdownInsertCommand(controller.value, command);
  onChanged(controller.text);
}

TextSpan buildMarkdownInlineTextSpan(String text, TextStyle baseStyle) {
  final markerStyle = baseStyle.copyWith(
    color: baseStyle.color?.withValues(alpha: 0.38) ?? const Color(0x77000000),
    fontWeight: FontWeight.w400,
  );
  final codeStyle = baseStyle.copyWith(
    fontFamily: 'Menlo',
    backgroundColor: const Color(0xFFECE8DC),
  );
  final linkStyle = baseStyle.copyWith(
    color: _sage,
    decoration: TextDecoration.underline,
    fontWeight: FontWeight.w700,
  );
  final spans = <InlineSpan>[];
  final pattern = RegExp(
    r'(\*\*[^*\n]+?\*\*|\*[^*\n]+?\*|~~[^~\n]+?~~|`[^`\n]+?`|\[[^\]\n]+?\]\([^) \n]+?\))',
  );
  var cursor = 0;
  for (final match in pattern.allMatches(text)) {
    if (match.start > cursor) {
      spans.add(TextSpan(text: text.substring(cursor, match.start)));
    }
    final token = match.group(0)!;
    spans.addAll(
      markdownInlineTokenSpans(
        token: token,
        baseStyle: baseStyle,
        markerStyle: markerStyle,
        codeStyle: codeStyle,
        linkStyle: linkStyle,
      ),
    );
    cursor = match.end;
  }
  if (cursor < text.length) {
    spans.add(TextSpan(text: text.substring(cursor)));
  }
  return TextSpan(style: baseStyle, children: spans);
}

List<InlineSpan> markdownInlineTokenSpans({
  required String token,
  required TextStyle baseStyle,
  required TextStyle markerStyle,
  required TextStyle codeStyle,
  required TextStyle linkStyle,
}) {
  if (token.startsWith('**') && token.endsWith('**')) {
    return [
      TextSpan(text: '**', style: markerStyle),
      TextSpan(
        text: token.substring(2, token.length - 2),
        style: baseStyle.copyWith(fontWeight: FontWeight.w900),
      ),
      TextSpan(text: '**', style: markerStyle),
    ];
  }
  if (token.startsWith('*') && token.endsWith('*')) {
    return [
      TextSpan(text: '*', style: markerStyle),
      TextSpan(
        text: token.substring(1, token.length - 1),
        style: baseStyle.copyWith(fontStyle: FontStyle.italic),
      ),
      TextSpan(text: '*', style: markerStyle),
    ];
  }
  if (token.startsWith('~~') && token.endsWith('~~')) {
    return [
      TextSpan(text: '~~', style: markerStyle),
      TextSpan(
        text: token.substring(2, token.length - 2),
        style: baseStyle.copyWith(decoration: TextDecoration.lineThrough),
      ),
      TextSpan(text: '~~', style: markerStyle),
    ];
  }
  if (token.startsWith('`') && token.endsWith('`')) {
    return [
      TextSpan(text: '`', style: markerStyle),
      TextSpan(text: token.substring(1, token.length - 1), style: codeStyle),
      TextSpan(text: '`', style: markerStyle),
    ];
  }
  final link = RegExp(r'^\[([^\]]+)\]\(([^)]+)\)$').firstMatch(token);
  if (link != null) {
    return [
      TextSpan(text: '[', style: markerStyle),
      TextSpan(text: link.group(1), style: linkStyle),
      TextSpan(text: '](', style: markerStyle),
      TextSpan(text: link.group(2), style: markerStyle),
      TextSpan(text: ')', style: markerStyle),
    ];
  }
  return [TextSpan(text: token)];
}

MarkdownInsertCommand frontmatterInsertCommand() {
  const before = '''---
title: ''';
  const placeholder = '标题';
  const after =
      '\nsource_url: ""\n'
      'source_platform: "manual"\n'
      'content_type: "manual_note"\n'
      'category: "手写笔记"\n'
      'summary: ""\n'
      'tags: ["手写笔记"]\n'
      'attachments: []\n'
      'attachment_details: []\n'
      '---\n\n';
  return MarkdownInsertCommand(
    before: before,
    after: after,
    placeholder: placeholder,
    selectionStartOffset: before.length,
    selectionEndOffset: before.length + placeholder.length,
  );
}

class ApiWorkflowDraft {
  const ApiWorkflowDraft({
    required this.name,
    required this.method,
    required this.endpoint,
    required this.successRule,
    required this.fields,
    required this.notes,
    this.headers = const {},
    this.queryParams = const {},
    this.bodyTemplate = '',
    this.timeoutSeconds = 18,
    this.retryCount = 0,
    this.enabled = true,
    this.inputKinds = const {'link'},
    this.primaryType = 'link_capture',
    this.parameterRoles = const {},
    this.parameterOptions = const {},
    this.responseRoles = const {},
    this.testPassed = false,
    this.priority = 999,
  });

  final String name;
  final String method;
  final String endpoint;
  final String successRule;
  final Map<String, String> fields;
  final String notes;
  final Map<String, String> headers;
  final Map<String, String> queryParams;
  final String bodyTemplate;
  final int timeoutSeconds;
  final int retryCount;
  final bool enabled;
  final Set<String> inputKinds;
  final String primaryType;
  final Map<String, String> parameterRoles;
  final Map<String, List<String>> parameterOptions;
  final Map<String, String> responseRoles;
  final bool testPassed;
  final int priority;

  factory ApiWorkflowDraft.fromJson(Map<String, dynamic> json) {
    final fields = json['fields'];
    final headers = json['headers'];
    final queryParams = json['query_params'] ?? json['query'];
    final inputKinds = parseWorkflowInputKinds(json['input_kinds']);
    return ApiWorkflowDraft(
      name: json['name']?.toString() ?? '自定义剪藏 API',
      method: normalizedWorkflowMethod(json['method']?.toString() ?? 'GET'),
      endpoint: json['endpoint']?.toString() ?? '',
      successRule:
          json['success_rule']?.toString() ??
          json['successRule']?.toString() ??
          'HTTP 2xx && title/content 字段存在',
      fields: fields is Map
          ? fields.map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            )
          : const <String, String>{},
      notes: json['notes']?.toString() ?? '',
      headers: headers is Map
          ? headers.map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            )
          : const <String, String>{},
      queryParams: queryParams is Map
          ? queryParams.map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            )
          : const <String, String>{},
      bodyTemplate:
          json['body_template']?.toString() ?? json['body']?.toString() ?? '',
      timeoutSeconds: _intInRange(
        json['timeout_seconds'],
        fallback: 18,
        min: 3,
        max: 120,
      ),
      retryCount: _intInRange(json['retry_count'], fallback: 0, min: 0, max: 5),
      enabled: json['enabled'] != false,
      inputKinds: inputKinds,
      primaryType:
          json['primary_type']?.toString() ??
          workflowCreatorTypeFromInputKinds(inputKinds),
      parameterRoles: _stringMapFromJson(json['parameter_roles']),
      parameterOptions: _stringListMapFromJson(json['parameter_options']),
      responseRoles: _stringMapFromJson(json['response_roles']),
      testPassed: json['test_passed'] == true,
      priority: _intInRange(json['priority'], fallback: 999, min: 0, max: 9999),
    );
  }

  Map<String, dynamic> toJson() => {
    'name': name,
    'method': method,
    'endpoint': endpoint,
    'success_rule': successRule,
    'headers': headers,
    'query_params': queryParams,
    'body_template': bodyTemplate,
    'timeout_seconds': timeoutSeconds,
    'retry_count': retryCount,
    'input_kinds': inputKinds.toList()..sort(),
    'primary_type': primaryType,
    'parameter_roles': parameterRoles,
    'parameter_options': parameterOptions,
    'response_roles': responseRoles,
    'test_passed': testPassed,
    'priority': priority,
    'fields': fields,
    'notes': notes,
    'enabled': enabled,
    'created_at': DateTime.now().toIso8601String(),
  };

  ApiWorkflowDraft copyWith({
    String? name,
    String? method,
    String? endpoint,
    String? successRule,
    Map<String, String>? fields,
    String? notes,
    Map<String, String>? headers,
    Map<String, String>? queryParams,
    String? bodyTemplate,
    int? timeoutSeconds,
    int? retryCount,
    bool? enabled,
    Set<String>? inputKinds,
    String? primaryType,
    Map<String, String>? parameterRoles,
    Map<String, List<String>>? parameterOptions,
    Map<String, String>? responseRoles,
    bool? testPassed,
    int? priority,
  }) {
    return ApiWorkflowDraft(
      name: name ?? this.name,
      method: method ?? this.method,
      endpoint: endpoint ?? this.endpoint,
      successRule: successRule ?? this.successRule,
      fields: fields ?? this.fields,
      notes: notes ?? this.notes,
      headers: headers ?? this.headers,
      queryParams: queryParams ?? this.queryParams,
      bodyTemplate: bodyTemplate ?? this.bodyTemplate,
      timeoutSeconds: timeoutSeconds ?? this.timeoutSeconds,
      retryCount: retryCount ?? this.retryCount,
      enabled: enabled ?? this.enabled,
      inputKinds: inputKinds ?? this.inputKinds,
      primaryType: primaryType ?? this.primaryType,
      parameterRoles: parameterRoles ?? this.parameterRoles,
      parameterOptions: parameterOptions ?? this.parameterOptions,
      responseRoles: responseRoles ?? this.responseRoles,
      testPassed: testPassed ?? this.testPassed,
      priority: priority ?? this.priority,
    );
  }

  String prettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}

class WorkflowRunDiagnostic {
  const WorkflowRunDiagnostic({
    required this.workflowName,
    required this.ok,
    required this.stage,
    required this.message,
    required this.createdAt,
    this.statusCode,
    this.mappedFields = const {},
  });

  final String workflowName;
  final bool ok;
  final String stage;
  final String message;
  final DateTime createdAt;
  final int? statusCode;
  final Map<String, String> mappedFields;

  factory WorkflowRunDiagnostic.fromJson(Map<String, dynamic> json) {
    final mapped = json['mapped_fields'];
    return WorkflowRunDiagnostic(
      workflowName: json['workflow_name']?.toString() ?? 'Unknown workflow',
      ok: json['ok'] == true,
      stage: json['stage']?.toString() ?? '未知阶段',
      message: json['message']?.toString() ?? '',
      statusCode: json['status_code'] is int
          ? json['status_code'] as int
          : int.tryParse(json['status_code']?.toString() ?? ''),
      mappedFields: mapped is Map
          ? mapped.map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            )
          : const <String, String>{},
      createdAt:
          DateTime.tryParse(json['created_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  Map<String, dynamic> toJson() => {
    'workflow_name': workflowName,
    'ok': ok,
    'stage': stage,
    'message': message,
    'status_code': statusCode,
    'mapped_fields': mappedFields,
    'created_at': createdAt.toIso8601String(),
  };
}

class SavedWorkflow {
  const SavedWorkflow({
    required this.path,
    required this.draft,
    required this.updatedAt,
  });

  final String path;
  final ApiWorkflowDraft draft;
  final DateTime updatedAt;
}

class WorkflowCreatorSession {
  const WorkflowCreatorSession({
    required this.id,
    required this.type,
    required this.name,
    required this.instructions,
    required this.messages,
    required this.updatedAt,
    this.draft,
    this.testInput = '',
  });

  final String id;
  final String type;
  final String name;
  final String instructions;
  final List<WorkflowCreatorSessionMessage> messages;
  final DateTime updatedAt;
  final ApiWorkflowDraft? draft;
  final String testInput;

  factory WorkflowCreatorSession.fromJson(Map<String, dynamic> json) {
    final messages = json['messages'];
    final draft = json['draft'];
    return WorkflowCreatorSession(
      id: json['id']?.toString() ?? const Uuid().v4(),
      type: json['type']?.toString() ?? 'link_capture',
      name: json['name']?.toString() ?? '',
      instructions: json['instructions']?.toString() ?? '',
      messages: messages is List
          ? messages
                .whereType<Map>()
                .map(
                  (item) => WorkflowCreatorSessionMessage.fromJson(
                    item.map((key, value) => MapEntry(key.toString(), value)),
                  ),
                )
                .toList()
          : const [],
      updatedAt:
          DateTime.tryParse(json['updated_at']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
      draft: draft is Map
          ? ApiWorkflowDraft.fromJson(
              draft.map((key, value) => MapEntry(key.toString(), value)),
            )
          : null,
      testInput: json['test_input']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'type': type,
    'name': name,
    'instructions': instructions,
    'messages': messages.map((message) => message.toJson()).toList(),
    'draft': draft?.toJson(),
    'test_input': testInput,
    'updated_at': updatedAt.toIso8601String(),
  };

  WorkflowCreatorSession copyWith({
    String? id,
    String? type,
    String? name,
    String? instructions,
    List<WorkflowCreatorSessionMessage>? messages,
    ApiWorkflowDraft? draft,
    String? testInput,
    DateTime? updatedAt,
  }) {
    return WorkflowCreatorSession(
      id: id ?? this.id,
      type: type ?? this.type,
      name: name ?? this.name,
      instructions: instructions ?? this.instructions,
      messages: messages ?? this.messages,
      draft: draft ?? this.draft,
      testInput: testInput ?? this.testInput,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  String prettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}

class WorkflowCreatorSessionMessage {
  const WorkflowCreatorSessionMessage({
    required this.isUser,
    required this.text,
  });

  final bool isUser;
  final String text;

  factory WorkflowCreatorSessionMessage.fromJson(Map<String, dynamic> json) {
    return WorkflowCreatorSessionMessage(
      isUser: json['is_user'] == true,
      text: json['text']?.toString() ?? '',
    );
  }

  Map<String, dynamic> toJson() => {'is_user': isUser, 'text': text};
}

int _compareSavedWorkflowPriority(SavedWorkflow a, SavedWorkflow b) {
  final type = a.draft.primaryType.compareTo(b.draft.primaryType);
  if (type != 0) return type;
  final priority = a.draft.priority.compareTo(b.draft.priority);
  if (priority != 0) return priority;
  final modified = b.updatedAt.compareTo(a.updatedAt);
  return modified == 0 ? a.path.compareTo(b.path) : modified;
}

class WorkflowHttpResult {
  const WorkflowHttpResult({
    required this.statusCode,
    required this.bodyPreview,
    this.json,
  });

  final int statusCode;
  final String bodyPreview;
  final Map<String, dynamic>? json;
}

int _intInRange(
  Object? value, {
  required int fallback,
  required int min,
  required int max,
}) {
  final parsed = value is int ? value : int.tryParse(value?.toString() ?? '');
  if (parsed == null) return fallback;
  if (parsed < min) return min;
  if (parsed > max) return max;
  return parsed;
}

Map<String, String> _stringMapFromJson(Object? value) {
  if (value is! Map) return const {};
  return value.map((key, item) => MapEntry(key.toString(), item.toString()));
}

Map<String, List<String>> _stringListMapFromJson(Object? value) {
  if (value is! Map) return const {};
  return value.map((key, item) {
    final list = item is List
        ? item.map((part) => part.toString().trim())
        : item.toString().split(',');
    return MapEntry(
      key.toString(),
      list.where((part) => part.isNotEmpty).toSet().toList(),
    );
  });
}

class ImportedDocumentContent {
  const ImportedDocumentContent({
    required this.markdownSection,
    required this.tags,
  });

  final String markdownSection;
  final List<String> tags;
}

enum CapabilityType {
  linkClip,
  imageOcr,
  audioTranscribe,
  videoTranscribe,
  pdfToMarkdown,
  wordToMarkdown,
  excelToMarkdown,
  aiOrganize,
  s3Upload,
}

class CapabilityInput {
  const CapabilityInput({
    required this.type,
    required this.value,
    this.file,
    this.variables = const {},
  });

  final CapabilityType type;
  final String value;
  final File? file;
  final Map<String, String> variables;
}

class CapabilityResult {
  const CapabilityResult({
    required this.ok,
    required this.moduleId,
    this.data,
    this.message,
    this.fallbackUsed = false,
  });

  final bool ok;
  final String moduleId;
  final Map<String, dynamic>? data;
  final String? message;
  final bool fallbackUsed;
}

abstract class CapabilityModule {
  CapabilityType get type;
  String get id;
  bool canHandle(CapabilityInput input);
  Future<CapabilityResult> run(CapabilityInput input);
}

class CapabilityRouter {
  const CapabilityRouter(this.modules);

  final List<CapabilityModule> modules;

  Future<CapabilityResult> run(CapabilityInput input) async {
    for (final module in modules) {
      if (!module.canHandle(input)) continue;
      final result = await module.run(input);
      if (result.ok) return result;
    }
    return CapabilityResult(
      ok: false,
      moduleId: 'capability_router',
      message: '没有可用的服务能力模块',
    );
  }
}

typedef ServiceRunDiagnostic = WorkflowRunDiagnostic;

class WebClipContent {
  const WebClipContent({
    required this.title,
    required this.content,
    required this.attachments,
  });

  final String title;
  final String content;
  final List<String> attachments;
}

List<ApiTemplate> defaultApiTemplates() => [
  ApiTemplate(
    name: '小红书笔记提取',
    platform: 'xiaohongshu',
    endpoint: 'https://cn.apihz.cn/api/caiji/xiaohongshu.php',
    successRule: 'response.code == 200',
    description: '内置模板，可编辑。提取标题、正文、作者、图片和视频。',
    fields: {
      'title': 'title',
      'content': 'desc',
      'author': 'nickname',
      'avatar': 'avatar',
      'images': 'data[].urlDefault',
      'video': 'video[].masterUrl',
    },
  ),
];

ApiWorkflowDraft apiTemplateWorkflowDraft(ApiTemplate template) {
  final isApiHz = template.endpoint.contains('apihz.cn');
  final inputKinds = template.inputKinds.isEmpty
      ? const {'link'}
      : Set<String>.from(template.inputKinds);
  final isLinkWorkflow = inputKinds.contains('link');
  return ApiWorkflowDraft(
    name: template.name,
    method: normalizedWorkflowMethod(template.method),
    endpoint: template.endpoint,
    successRule: template.successRule,
    notes: template.description,
    headers: template.headers,
    bodyTemplate: template.bodyTemplate,
    timeoutSeconds: 20,
    retryCount: 1,
    inputKinds: inputKinds,
    queryParams: template.queryParams.isNotEmpty
        ? template.queryParams
        : isApiHz
        ? const {
            'id': 'paste-api-id-here',
            'key': 'paste-api-key-here',
            'url': '{url_apihz}',
          }
        : isLinkWorkflow
        ? const {'url': '{url}'}
        : const {},
    fields: {...template.fields, 'source_url': 'source_url|url|link'},
  );
}

class MdAllHome extends StatefulWidget {
  const MdAllHome({super.key});

  @override
  State<MdAllHome> createState() => _MdAllHomeState();
}

class _MdAllHomeState extends State<MdAllHome> with WidgetsBindingObserver {
  final _storage = const FlutterSecureStorage(
    mOptions: MacOsOptions(
      accountName: 'mdall_secure_storage',
      usesDataProtectionKeychain: false,
    ),
  );
  final _recorder = AudioRecorder();
  final _imagePicker = ImagePicker();
  final _uuid = const Uuid();
  final _editor = TextEditingController();
  final _linkController = TextEditingController();
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _apiIdController = TextEditingController();
  final _apiKeyController = TextEditingController();
  final _s3EndpointController = TextEditingController();
  final _s3BucketController = TextEditingController();
  final _s3AccessKeyController = TextEditingController();
  final _s3SecretKeyController = TextEditingController();
  final _s3RegionController = TextEditingController();
  final _s3PublicBaseController = TextEditingController();
  final _aiBaseUrlController = TextEditingController();
  final _aiModelController = TextEditingController();
  final _aiKeyController = TextEditingController();
  final _notePathPatternController = TextEditingController(
    text: defaultNotePathPattern,
  );
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  final _appFlowyEditorKey = GlobalKey<_AppFlowyMarkdownBodyEditorState>();
  StreamSubscription<List<SharedMediaFile>>? _sharingSubscription;

  MdSection _section = MdSection.inbox;
  late Future<void> _boot;
  Directory? _vault;
  CaptureItem? _selected;
  PendingAiReview? _pendingAiReview;
  bool _preview = true;
  bool _busy = false;
  bool _isRecording = false;
  bool _autoExtractImportedText = true;
  bool _autoOcrImages = true;
  bool _autoTranscribeAudio = true;
  bool _autoTranscribeVideo = true;
  CapturedMediaTextPolicy _capturedMediaTextPolicy =
      CapturedMediaTextPolicy.auto;
  bool _autoParseDocuments = true;
  bool _autoEnhanceWithAi = true;
  DateTime? _recordingStartedAt;
  String? _recordingPath;
  String _status = '准备就绪';
  String _permissionStatus = '尚未检查';
  String _backupStatus = '尚未生成备份';
  String? _lastS3TestUrl;
  String? _lastS3TestMessage;
  String? _lastAiTestMessage;
  double _macArticleListWidth = 304;
  String? _lastRemoteBackupUrl;
  String? _workflowDebugAdvice;
  String? _workflowDebugAdviceKey;
  bool _debuggingWorkflow = false;
  Offset? _drawerDragStart;
  bool _drawerDragOpened = false;
  String? _lastCompletedCaptureKey;
  DateTime? _lastCompletedCaptureAt;
  String? _inboxSelectionAnchor;
  bool _inboxMultiSelectMode = false;
  InboxFilter _inboxFilter = const InboxFilter();
  Timer? _settingsSaveDebounce;
  bool _savingSettings = false;
  bool _settingsAutoSavePending = false;
  String _settingsSaveStatus = '自动保存已开启';
  SettingsSection _settingsInitialSection = SettingsSection.vault;
  bool _secureStorageAvailable = true;
  Object? _lastSecureStorageError;
  Map<String, String>? _macLocalSettingsCache;
  final List<WorkflowRunDiagnostic> _workflowDiagnostics = [];
  final List<ProcessingTask> _tasks = [];

  final List<CaptureItem> _items = [];
  final List<SavedWorkflow> _savedWorkflows = [];
  final List<WorkflowCreatorSession> _workflowCreatorSessions = [];
  final List<ApiTemplate> _templates = defaultApiTemplates();
  final List<_QueuedProcessingTask> _taskQueue = [];
  final Set<String> _activeCaptureKeys = {};
  final Set<String> _selectedInboxPaths = {};
  String? _apiStudioInitialCreatorType;
  int _apiStudioCreatorRequestId = 0;
  bool _processingTaskQueue = false;
  bool _dockCollapsedByScroll = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _processTextChannel.setMethodCallHandler(_handleProcessTextMethodCall);
    _boot = _bootstrap();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _processTextChannel.setMethodCallHandler(null);
    _settingsSaveDebounce?.cancel();
    _editor.dispose();
    _linkController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    _apiIdController.dispose();
    _apiKeyController.dispose();
    _s3EndpointController.dispose();
    _s3BucketController.dispose();
    _s3AccessKeyController.dispose();
    _s3SecretKeyController.dispose();
    _s3RegionController.dispose();
    _s3PublicBaseController.dispose();
    _aiBaseUrlController.dispose();
    _aiModelController.dispose();
    _aiKeyController.dispose();
    _notePathPatternController.dispose();
    _recorder.dispose();
    _sharingSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      unawaited(_flushSettingsAutoSave());
    }
  }

  Future<dynamic> _handleProcessTextMethodCall(MethodCall call) async {
    if (call.method != 'processText') return null;
    final text = call.arguments?.toString() ?? '';
    final normalized = normalizeSharedText([text]);
    if (normalized.isEmpty) return null;
    _linkController.text = normalized;
    await _captureText(presetText: normalized);
    return null;
  }

  void _recordSecureStorageError(Object error) {
    _secureStorageAvailable = false;
    _lastSecureStorageError = error;
  }

  String _secureStorageErrorSummary() {
    final error = _lastSecureStorageError;
    if (error == null) return '本地配置存储暂不可用';
    if (error is PlatformException && error.code == '-34018') {
      return 'macOS 钥匙串权限缺失（-34018）';
    }
    final text = error.toString();
    if (text.contains('-34018')) return 'macOS 钥匙串权限缺失（-34018）';
    return text.length > 120 ? '${text.substring(0, 120)}...' : text;
  }

  Future<String?> _safeStorageRead(String key) async {
    if (Platform.isMacOS) {
      try {
        final settings = await _readMacLocalSettings();
        return settings[key];
      } catch (error) {
        _recordSecureStorageError(error);
        return null;
      }
    }
    try {
      return await _storage.read(key: key);
    } catch (error) {
      _recordSecureStorageError(error);
      return null;
    }
  }

  Future<bool> _safeStorageWrite({
    required String key,
    required String value,
  }) async {
    if (Platform.isMacOS) {
      try {
        final settings = await _readMacLocalSettings();
        settings[key] = value;
        await _writeMacLocalSettings(settings);
        _secureStorageAvailable = true;
        _lastSecureStorageError = null;
        return true;
      } catch (error) {
        _recordSecureStorageError(error);
        return false;
      }
    }
    try {
      await _storage.write(key: key, value: value);
      return true;
    } catch (error) {
      _recordSecureStorageError(error);
      return false;
    }
  }

  Future<File> _macLocalSettingsFile() async {
    final directory = await getApplicationSupportDirectory();
    final mdAllDirectory = Directory(p.join(directory.path, 'mdAll'));
    await mdAllDirectory.create(recursive: true);
    return File(p.join(mdAllDirectory.path, 'local_settings.json'));
  }

  Future<Map<String, String>> _readMacLocalSettings() async {
    final cached = _macLocalSettingsCache;
    if (cached != null) return cached;
    final file = await _macLocalSettingsFile();
    if (!await file.exists()) {
      _macLocalSettingsCache = <String, String>{};
      return _macLocalSettingsCache!;
    }
    final content = await file.readAsString();
    if (content.trim().isEmpty) {
      _macLocalSettingsCache = <String, String>{};
      return _macLocalSettingsCache!;
    }
    final decoded = jsonDecode(content);
    if (decoded is! Map) {
      throw const FormatException('macOS 本地设置文件格式错误');
    }
    _macLocalSettingsCache = decoded.map(
      (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
    );
    return _macLocalSettingsCache!;
  }

  Future<void> _writeMacLocalSettings(Map<String, String> settings) async {
    final file = await _macLocalSettingsFile();
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      const JsonEncoder.withIndent('  ').convert(settings),
      flush: true,
    );
    if (await file.exists()) {
      await file.delete();
    }
    await temp.rename(file.path);
    _macLocalSettingsCache = Map<String, String>.from(settings);
  }

  Future<void> _bootstrap() async {
    final support = await getApplicationDocumentsDirectory();
    final storedVaultPath = await _safeStorageRead('vault_path');
    _vault = Directory(
      storedVaultPath?.trim().isNotEmpty == true
          ? storedVaultPath!.trim()
          : p.join(support.path, 'mdAll Vault'),
    );
    await _ensureVault();
    _apiIdController.text = await _safeStorageRead('apihz_id') ?? '';
    _apiKeyController.text = await _safeStorageRead('apihz_key') ?? '';
    _s3EndpointController.text =
        await _safeStorageRead('s3_endpoint') ?? _defaultS3Endpoint;
    _s3BucketController.text =
        await _safeStorageRead('s3_bucket') ?? _defaultS3Bucket;
    _s3AccessKeyController.text =
        await _safeStorageRead('s3_access_key') ?? _defaultS3AccessKey;
    _s3SecretKeyController.text =
        await _safeStorageRead('s3_secret_key') ?? _defaultS3SecretKey;
    _s3RegionController.text =
        await _safeStorageRead('s3_region') ?? _defaultS3Region;
    _s3PublicBaseController.text =
        await _safeStorageRead('s3_public_base') ?? _defaultS3PublicBase;
    _aiBaseUrlController.text =
        await _safeStorageRead('ai_base_url') ?? _defaultAiBaseUrl;
    _aiModelController.text =
        await _safeStorageRead('ai_model') ?? _defaultAiModel;
    _aiKeyController.text = await _safeStorageRead('ai_key') ?? _defaultAiKey;
    _notePathPatternController.text =
        await _safeStorageRead('note_path_pattern') ?? defaultNotePathPattern;
    _lastRemoteBackupUrl = await _safeStorageRead('last_remote_backup_url');
    _macArticleListWidth =
        double.tryParse(
          await _safeStorageRead('mac_article_list_width') ?? '',
        )?.clamp(240, 460).toDouble() ??
        304;
    _autoExtractImportedText =
        (await _safeStorageRead('auto_extract_imported_text')) != 'false';
    _autoOcrImages = (await _safeStorageRead('auto_ocr_images')) != 'false';
    _autoTranscribeAudio =
        (await _safeStorageRead('auto_transcribe_audio')) != 'false';
    _autoTranscribeVideo =
        (await _safeStorageRead('auto_transcribe_video')) != 'false';
    _capturedMediaTextPolicy = capturedMediaTextPolicyFromStorage(
      await _safeStorageRead('captured_media_text_policy'),
    );
    _autoParseDocuments =
        (await _safeStorageRead('auto_parse_documents')) != 'false';
    _autoEnhanceWithAi =
        (await _safeStorageRead('auto_enhance_with_ai')) != 'false';
    if (_defaultAiBaseUrl.isNotEmpty ||
        _defaultAiModel.isNotEmpty ||
        _defaultAiKey.isNotEmpty ||
        _defaultS3Endpoint.isNotEmpty ||
        _defaultS3Bucket.isNotEmpty ||
        _defaultS3AccessKey.isNotEmpty ||
        _defaultS3SecretKey.isNotEmpty ||
        _defaultS3Region.isNotEmpty ||
        _defaultS3PublicBase.isNotEmpty) {
      await _saveSettings(showMessage: false);
    }
    var loadedCount = await _loadNotes();
    await _loadSavedWorkflows();
    await _loadWorkflowCreatorSessions();
    await _loadWorkflowDiagnostics();
    if (_items.isEmpty) {
      await _createWelcomeNote();
      loadedCount = _items.length;
    }
    await _refreshBackupStatus();
    await _refreshPermissionStatus();
    _installSettingsAutoSaveListeners();
    await _setupIncomingShares();
    await _setupIncomingProcessText();
    if (mounted) {
      setState(() {
        _status = loadedCount > 0 ? '已加载 $loadedCount 篇笔记' : 'Vault 已初始化';
      });
    }
  }

  void _installSettingsAutoSaveListeners() {
    for (final controller in [
      _apiIdController,
      _apiKeyController,
      _s3EndpointController,
      _s3BucketController,
      _s3AccessKeyController,
      _s3SecretKeyController,
      _s3RegionController,
      _s3PublicBaseController,
      _aiBaseUrlController,
      _aiModelController,
      _aiKeyController,
      _notePathPatternController,
    ]) {
      controller.addListener(_scheduleSettingsAutoSave);
    }
  }

  void _scheduleSettingsAutoSave() {
    _settingsSaveDebounce?.cancel();
    _settingsAutoSavePending = true;
    if (mounted) {
      setState(() => _settingsSaveStatus = '正在自动保存...');
    }
    _settingsSaveDebounce = Timer(const Duration(milliseconds: 650), () {
      unawaited(_saveSettings(showMessage: false, auto: true));
    });
  }

  Future<bool> _flushSettingsAutoSave() async {
    _settingsSaveDebounce?.cancel();
    if (!_settingsAutoSavePending && !_savingSettings) {
      return _secureStorageAvailable;
    }
    return _saveSettings(showMessage: false, auto: true);
  }

  Future<void> _ensureVault() async {
    final root = _vault;
    if (root == null) return;
    for (final dir in mdAllVaultFolders()) {
      await Directory(p.join(root.path, dir)).create(recursive: true);
    }
    await ensureTemplateReadme(root);
  }

  Future<void> _refreshBackupStatus() async {
    final root = _vault;
    final summary = root == null
        ? 'Vault 尚未初始化'
        : latestVaultBackupSummary(root);
    if (!mounted) {
      _backupStatus = summary;
      return;
    }
    setState(() => _backupStatus = summary);
  }

  Future<int> _loadNotes({String? preferredPath}) async {
    final root = _vault;
    if (root == null || !root.existsSync()) return 0;
    final files =
        root
            .listSync(recursive: true)
            .whereType<File>()
            .where((file) => isUserMarkdownNoteFile(root, file))
            .toList()
          ..sort(
            (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
          );

    _items
      ..clear()
      ..addAll(
        files.take(maxLoadedVaultNotes).map((file) {
          final markdown = file.readAsStringSync();
          final title = _extractTitle(
            markdown,
            p.basenameWithoutExtension(file.path),
          );
          final bodySummary = firstReadableMarkdownLine(
            markdownPreviewBody(markdown),
          );
          final summary =
              _frontmatterValue(markdown, 'summary') ??
              _extractSection(markdown, 'AI 摘要') ??
              (bodySummary.isEmpty
                  ? '这篇笔记已保存到本地 Vault，可继续编辑、复制或分享。'
                  : bodySummary);
          final tags = frontmatterTags(markdown);
          return CaptureItem(
            id: file.path,
            title: title,
            source: _frontmatterValue(markdown, 'source_platform') ?? 'local',
            summary: summary,
            markdown: markdown,
            tags: tags,
            attachments: _extractAttachments(markdown),
            path: file.path,
            createdAt: file.lastModifiedSync(),
          );
        }),
      );
    if (_items.isNotEmpty) {
      final visiblePaths = _items.map((item) => item.path).toSet();
      _selectedInboxPaths.removeWhere((path) => !visiblePaths.contains(path));
      if (_inboxSelectionAnchor != null &&
          !visiblePaths.contains(_inboxSelectionAnchor)) {
        _inboxSelectionAnchor = null;
      }
      final targetPath = preferredPath ?? _selected?.path;
      _selected = targetPath == null
          ? null
          : selectedCaptureItem(_items, targetPath);
      if (_selected == null) {
        _editor.clear();
      } else {
        _editor.text = _selected!.markdown;
      }
    } else {
      _selected = null;
      _editor.clear();
      _selectedInboxPaths.clear();
      _inboxSelectionAnchor = null;
    }
    return _items.length;
  }

  Future<void> _loadWorkflowDiagnostics() async {
    final root = _vault;
    if (root == null) return;
    final logsDir = Directory(p.join(root.path, 'Logs'));
    if (!logsDir.existsSync()) return;
    final files =
        logsDir
            .listSync()
            .whereType<File>()
            .where((file) => file.path.endsWith('-workflow-diagnostics.json'))
            .toList()
          ..sort(
            (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
          );
    final loaded = <WorkflowRunDiagnostic>[];
    for (final file in files.take(6)) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is List) {
          loaded.addAll(
            decoded.whereType<Map>().map(
              (item) => WorkflowRunDiagnostic.fromJson(
                item.map((key, value) => MapEntry(key.toString(), value)),
              ),
            ),
          );
        }
      } catch (_) {
        continue;
      }
    }
    _workflowDiagnostics
      ..clear()
      ..addAll(loaded.take(20));
  }

  Future<void> _loadSavedWorkflows() async {
    final root = _vault;
    if (root == null) return;
    final workflowsDir = Directory(p.join(root.path, 'Workflows'));
    final files = sortedWorkflowJsonFiles(workflowsDir);
    final loaded = <SavedWorkflow>[];
    for (final file in files) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is! Map) continue;
        loaded.add(
          SavedWorkflow(
            path: file.path,
            draft: ApiWorkflowDraft.fromJson(
              decoded.map((key, value) => MapEntry(key.toString(), value)),
            ),
            updatedAt: file.lastModifiedSync(),
          ),
        );
      } catch (_) {
        continue;
      }
    }
    _savedWorkflows
      ..clear()
      ..addAll(loaded..sort(_compareSavedWorkflowPriority));
  }

  Future<void> _loadWorkflowCreatorSessions() async {
    final root = _vault;
    if (root == null) return;
    final draftsDir = Directory(p.join(root.path, 'Workflows', 'Drafts'));
    final loaded = <WorkflowCreatorSession>[];
    for (final file in sortedWorkflowCreatorSessionFiles(draftsDir)) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is! Map) continue;
        loaded.add(
          WorkflowCreatorSession.fromJson(
            decoded.map((key, value) => MapEntry(key.toString(), value)),
          ),
        );
      } catch (_) {
        continue;
      }
    }
    _workflowCreatorSessions
      ..clear()
      ..addAll(loaded.take(20));
  }

  Future<void> _saveWorkflowCreatorSession(
    WorkflowCreatorSession session,
  ) async {
    final root = _vault;
    if (root == null) return;
    final draftsDir = Directory(p.join(root.path, 'Workflows', 'Drafts'));
    await draftsDir.create(recursive: true);
    for (final oldFile in draftsDir.listSync().whereType<File>().where(
      (file) => p.basename(file.path).startsWith('${session.id}-'),
    )) {
      await oldFile.delete();
    }
    final file = File(
      p.join(draftsDir.path, workflowCreatorSessionFileName(session)),
    );
    await file.writeAsString(session.prettyJson());
    await _loadWorkflowCreatorSessions();
    if (mounted) setState(() {});
  }

  Future<void> _deleteWorkflowCreatorSession(String id) async {
    final root = _vault;
    if (root == null) return;
    final draftsDir = Directory(p.join(root.path, 'Workflows', 'Drafts'));
    if (!await draftsDir.exists()) return;
    for (final oldFile in draftsDir.listSync().whereType<File>().where(
      (file) => p.basename(file.path).startsWith('$id-'),
    )) {
      await oldFile.delete();
    }
    await _loadWorkflowCreatorSessions();
    if (mounted) setState(() {});
  }

  Future<void> _createWelcomeNote() async {
    final markdown = await _buildMarkdown(
      title: '欢迎使用 mdAll',
      sourceUrl: 'mdall://welcome',
      platform: 'welcome',
      author: 'mdAll',
      content:
          'mdAll 会把网页、社交平台链接、录音、图片、PDF、Word、Excel 等内容整理成 Markdown 文件，并保存在本地 Vault。',
      summary: '这是你的第一个本地 Markdown 笔记。你可以编辑、复制、分享，也可以从底部 Dock 开始新的采集。',
      tags: ['mdAll', 'Vault', 'Markdown'],
      attachments: const [],
    );
    await _saveMarkdown('Inbox', '欢迎使用 mdAll', markdown, openEditor: false);
  }

  Future<void> _createBlankNote() async {
    const title = '未命名笔记';
    final markdown = buildBlankMarkdownNote(title);
    await _saveMarkdown('Inbox', title, markdown);
    setState(() => _preview = false);
  }

  Future<String> _buildMarkdown({
    required String title,
    required String sourceUrl,
    required String platform,
    String contentType = 'clipping',
    required String author,
    required String content,
    required String summary,
    required List<String> tags,
    required List<String> attachments,
    String category = '',
  }) async {
    final root = _vault;
    final template = root == null
        ? null
        : await loadMarkdownTemplateForPlatform(root, platform);
    if (template == null) {
      return buildMdAllMarkdown(
        title: title,
        sourceUrl: sourceUrl,
        platform: platform,
        contentType: contentType,
        author: author,
        content: content,
        summary: summary,
        tags: tags,
        attachments: attachments,
        category: category,
      );
    }
    return renderMarkdownTemplate(
      template: template,
      title: title,
      sourceUrl: sourceUrl,
      platform: platform,
      contentType: contentType,
      author: author,
      content: content,
      summary: summary,
      tags: tags,
      attachments: attachments,
      category: category,
    );
  }

  Future<File?> _saveMarkdown(
    String folder,
    String title,
    String markdown, {
    bool openEditor = true,
  }) async {
    final root = _vault;
    if (root == null) return null;
    final now = DateTime.now();
    final relativePath = renderVaultNoteRelativePath(
      pattern: _notePathPatternController.text,
      fallbackFolder: folder,
      title: title,
      markdown: markdown,
      now: now,
    );
    final file = uniqueFileCandidate(File(p.join(root.path, relativePath)));
    await file.parent.create(recursive: true);
    await file.writeAsString(markdown);
    await _loadNotes(preferredPath: file.path);
    setState(() {
      _status = '已保存到 ${p.relative(file.path, from: root.path)}';
      _section = openEditor ? MdSection.editor : MdSection.inbox;
    });
    return file;
  }

  Future<void> _prepareAiReviewForSavedNote({
    required File? file,
    required String content,
    required String fallbackTitle,
    required List<String> fallbackTags,
  }) async {
    if (!_autoEnhanceWithAi || file == null || content.trim().isEmpty) return;
    try {
      final ai = await _enhanceWithAi(content);
      if (!mounted) return;
      setState(() {
        _pendingAiReview = PendingAiReview(
          notePath: file.path,
          enhancement: ai,
          fallbackTitle: fallbackTitle,
          fallbackTags: fallbackTags,
        );
        _status = aiEnhancementReadyNotice(ai);
        _section = MdSection.editor;
      });
      _showSnack(aiEnhancementReadyNotice(ai));
    } catch (error) {
      if (!mounted) return;
      setState(() => _status = '已保存，AI 整理失败');
      _showSnack('AI 整理失败，已保留本地摘要：$error');
    }
  }

  Future<void> _captureText({
    String? presetText,
    bool enqueue = true,
    String? originalInput,
    bool skipPreflight = false,
  }) async {
    final input = (presetText ?? _linkController.text).trim();
    if (input.isEmpty) {
      _showSnack('请输入链接或正文');
      return;
    }
    final urls = urlsInText(input);
    if (enqueue && urls.length > 1) {
      final confirmed = await _confirmTextCapturePreflight(input);
      if (!confirmed) {
        _showSnack('已取消采集，没有写入本地或调用 API');
        return;
      }
      if (!await _confirmLinkCaptureCapability(urls.first)) return;
      _showSnack('已识别 ${urls.length} 个链接，已加入队列');
      for (final url in urls) {
        unawaited(
          _captureText(
            presetText: url,
            originalInput: input,
            skipPreflight: true,
          ),
        );
      }
      if (_linkController.text.trim() == input) {
        _linkController.clear();
      }
      return;
    }
    final taskInput = enqueue && urls.length == 1 ? urls.first : input;
    final contextInput = originalInput ?? input;
    if (enqueue) {
      if (!skipPreflight) {
        final confirmed = await _confirmTextCapturePreflight(input);
        if (!confirmed) {
          _showSnack('已取消采集，没有写入本地或调用 API');
          return;
        }
      }
      if (urls.isNotEmpty && !await _confirmLinkCaptureCapability(urls.first)) {
        return;
      }
      final key = captureDedupKey(taskInput);
      if (_activeCaptureKeys.contains(key)) {
        _showSnack('这条内容正在整理，已避免重复提交');
        return;
      }
      if (urls.isEmpty &&
          captureRecentlyCompleted(
            key: key,
            lastKey: _lastCompletedCaptureKey,
            lastAt: _lastCompletedCaptureAt,
            now: DateTime.now(),
          )) {
        _showSnack('这条内容刚刚整理过，已避免重复保存');
        return;
      }
      _activeCaptureKeys.add(key);
      try {
        await _runProcessingTask(
          label: taskLabelForTextInput(taskInput),
          kind: 'text',
          payload: taskInput,
          action: () => _captureText(
            presetText: taskInput,
            enqueue: false,
            originalInput: contextInput,
          ),
        );
      } finally {
        _activeCaptureKeys.remove(key);
      }
      return;
    }
    setState(() {
      _busy = true;
      _status = '正在整理内容';
    });
    try {
      final linkUrl = firstUrlInText(input);
      final isLink = linkUrl != null;
      Map<String, dynamic>? apiData;
      if (isLink) {
        final existing = _existingNoteForSourceUrl(linkUrl);
        if (existing != null) {
          final choice = await _confirmDuplicateCapture(existing, linkUrl);
          if (choice == _DuplicateCaptureChoice.cancel) {
            setState(() => _status = '已取消重复剪藏');
            return;
          }
          if (choice == _DuplicateCaptureChoice.openExisting) {
            _openExistingCapture(existing);
            return;
          }
        }
        final capability = await _callCapability(
          CapabilityInput(type: CapabilityType.linkClip, value: linkUrl),
        );
        apiData = capability.data;
        if (capability.message?.trim().isNotEmpty == true) {
          _showSnack(capability.message!);
        }
      }
      final rawTitle = (apiData?['title'] ?? _titleFromText(contextInput))
          .toString();
      final content = _markdownFromApiText(
        (apiData?['desc'] ?? apiData?['content'] ?? contextInput).toString(),
      );
      final author = (apiData?['nickname'] ?? apiData?['author'] ?? '')
          .toString();
      final attachments = apiData?['attachments'] is List
          ? (apiData?['attachments'] as List).whereType<String>().toList()
          : [
              ..._extractImageUrls(apiData),
              ..._extractVideoUrls(apiData),
              ..._extractAudioUrls(apiData),
            ];
      final mirroredAttachments = await _mirrorRemoteAttachments(attachments);
      final fallbackTags = _autoTags(contextInput, content);
      final fallbackSummary = _summarize(content);
      final title = rawTitle.trim().isEmpty ? '未命名采集' : rawTitle.trim();
      final markdown = await _buildMarkdown(
        title: title,
        sourceUrl: linkUrl ?? '',
        platform:
            apiData?['platform']?.toString() ??
            (isLink ? platformFromUrl(linkUrl) : 'manual'),
        author: author,
        content: content,
        summary: fallbackSummary,
        tags: fallbackTags,
        attachments: mirroredAttachments,
      );
      final folder = captureFolderForPlatform(
        isLink ? platformFromUrl(linkUrl) : 'manual',
      );
      final saved = await _saveMarkdown(folder, title, markdown);
      await _autoProcessCapturedMedia(
        file: saved,
        attachments: mirroredAttachments,
      );
      await _prepareAiReviewForSavedNote(
        file: saved,
        content: content,
        fallbackTitle: title,
        fallbackTags: fallbackTags,
      );
      _lastCompletedCaptureKey = captureDedupKey(taskInput);
      _lastCompletedCaptureAt = DateTime.now();
      if (_linkController.text.trim() == input ||
          _linkController.text.trim() == taskInput) {
        _linkController.clear();
      }
    } catch (error) {
      setState(() => _status = '整理失败：$error');
      _showSnack('整理失败，可到设置里的服务能力和调试日志查看原因');
      rethrow;
    } finally {
      setState(() => _busy = false);
    }
  }

  CaptureItem? _existingNoteForSourceUrl(String sourceUrl) {
    final normalized = normalizeSourceUrlForDuplicateCheck(sourceUrl);
    if (normalized.isEmpty) return null;
    for (final item in _items) {
      final itemSource = _frontmatterValue(item.markdown, 'source_url') ?? '';
      if (normalizeSourceUrlForDuplicateCheck(itemSource) == normalized &&
          File(item.path).existsSync()) {
        return item;
      }
    }
    return null;
  }

  Future<_DuplicateCaptureChoice> _confirmDuplicateCapture(
    CaptureItem existing,
    String sourceUrl,
  ) async {
    final choice = await showDialog<_DuplicateCaptureChoice>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('这条链接已保存过'),
        content: Text(
          'Vault 里已经有一篇来源相同的笔记：\n\n${existing.title}\n\n$sourceUrl',
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(_DuplicateCaptureChoice.cancel),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(
              dialogContext,
            ).pop(_DuplicateCaptureChoice.openExisting),
            child: const Text('打开已有笔记'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(
              dialogContext,
            ).pop(_DuplicateCaptureChoice.saveCopy),
            child: const Text('仍然保存一份'),
          ),
        ],
      ),
    );
    return choice ?? _DuplicateCaptureChoice.cancel;
  }

  void _openExistingCapture(CaptureItem item) {
    final openEditor = shouldOpenEditorOnInboxSelect(
      MediaQuery.sizeOf(context).width,
    );
    setState(() {
      _selected = item;
      _editor.text = item.markdown;
      _section = openEditor ? MdSection.editor : MdSection.inbox;
      _status = '已打开已有笔记';
    });
    _showSnack('已打开已有笔记');
  }

  Future<Map<String, dynamic>?> _callBuiltInTemplate(String url) async {
    final template = _builtInTemplateForUrl(url);
    if (template == null) return null;
    final diagnostics = <WorkflowRunDiagnostic>[];
    try {
      final uri = Uri.parse(template.endpoint).replace(
        queryParameters: {
          'id': _apiIdController.text.trim(),
          'key': _apiKeyController.text.trim(),
          'url': apiHzUrlValue(url),
        },
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 18));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        diagnostics.add(
          _templateDiagnostic(
            template,
            ok: false,
            stage: 'HTTP 请求',
            message:
                'HTTP ${response.statusCode}: ${utf8.decode(response.bodyBytes, allowMalformed: true)}',
            statusCode: response.statusCode,
          ),
        );
        await _recordWorkflowDiagnostics(diagnostics);
        return null;
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        diagnostics.add(
          _templateDiagnostic(
            template,
            ok: false,
            stage: 'JSON 解析',
            message: '返回内容不是 JSON 对象',
            statusCode: response.statusCode,
          ),
        );
        await _recordWorkflowDiagnostics(diagnostics);
        return null;
      }
      final data = decoded;
      if (!apiTemplateResponseLooksSuccessful(
        template,
        data,
        statusCode: response.statusCode,
      )) {
        diagnostics.add(
          _templateDiagnostic(
            template,
            ok: false,
            stage: '成功规则',
            message: data['msg']?.toString() ?? '未满足 ${template.successRule}',
            statusCode: response.statusCode,
          ),
        );
        await _recordWorkflowDiagnostics(diagnostics);
        return null;
      }
      final mapped = mapApiTemplateResponse(template, data, sourceUrl: url);
      diagnostics.add(
        _templateDiagnostic(
          template,
          ok: true,
          stage: '字段映射',
          message: '内置模板已命中可用字段',
          statusCode: response.statusCode,
          mappedFields: _diagnosticMappedFields(mapped),
        ),
      );
      await _recordWorkflowDiagnostics(diagnostics);
      return {...data, ...mapped, 'platform': template.platform};
    } catch (error) {
      diagnostics.add(
        _templateDiagnostic(
          template,
          ok: false,
          stage: '异常',
          message: error.toString(),
        ),
      );
      await _recordWorkflowDiagnostics(diagnostics);
      debugPrint('Built-in template ${template.name} failed: $error');
      return null;
    }
  }

  ApiTemplate? _builtInTemplateForUrl(String url) {
    final platform = platformFromUrl(url);
    return _templates
        .where((template) => template.platform == platform)
        .firstOrNull;
  }

  Future<Map<String, dynamic>?> _fetchGenericWebClip(String url) async {
    try {
      final response = await http
          .get(
            Uri.parse(url),
            headers: const {
              'User-Agent':
                  'Mozilla/5.0 AppleWebKit/537.36 mdAll/1.0 Markdown clipper',
              'Accept':
                  'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
            },
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      final contentType = response.headers['content-type'] ?? '';
      if (contentType.isNotEmpty && !contentType.contains('html')) {
        return null;
      }
      final clip = webClipContentFromHtml(
        url: url,
        html: utf8.decode(response.bodyBytes, allowMalformed: true),
      );
      if (clip.content.trim().isEmpty) return null;
      return {
        'title': clip.title,
        'content': clip.content,
        'attachments': clip.attachments,
        'platform': platformFromUrl(url),
      };
    } catch (_) {
      return null;
    }
  }

  Future<CapabilityResult> _callCapability(CapabilityInput input) {
    switch (input.type) {
      case CapabilityType.linkClip:
        return _runLinkClipCapability(input.value);
      case CapabilityType.imageOcr:
        return _runImageOcrCapability(input.value);
      case CapabilityType.audioTranscribe:
      case CapabilityType.videoTranscribe:
        return Future.value(
          CapabilityResult(
            ok: false,
            moduleId: 'openai-compatible-transcription',
            message: '语音转文字服务尚未配置，已仅保留附件链接',
          ),
        );
      case CapabilityType.pdfToMarkdown:
      case CapabilityType.wordToMarkdown:
      case CapabilityType.excelToMarkdown:
        return Future.value(
          CapabilityResult(
            ok: false,
            moduleId: 'local-document-parser',
            message: '文档解析由本地解析模块处理',
          ),
        );
      case CapabilityType.aiOrganize:
      case CapabilityType.s3Upload:
        return Future.value(
          CapabilityResult(
            ok: false,
            moduleId: 'settings-backed-service',
            message: '该服务由现有设置模块处理',
          ),
        );
    }
  }

  Future<CapabilityResult> _runLinkClipCapability(String url) async {
    final template = _builtInTemplateForUrl(url);
    final canUseBuiltIn =
        template != null &&
        _apiIdController.text.trim().isNotEmpty &&
        _apiKeyController.text.trim().isNotEmpty;
    if (canUseBuiltIn) {
      final data = await _callBuiltInTemplate(url);
      if (data != null) {
        return CapabilityResult(
          ok: true,
          moduleId: 'built_in:${template.name}',
          data: _normalizeCapabilityData(data),
        );
      }
    }

    final fallback = await _fetchGenericWebClip(url);
    if (fallback != null) {
      fallback['service_status'] = 'fallback';
      fallback['fallback_used'] = 'generic_web';
      return CapabilityResult(
        ok: true,
        moduleId: 'generic_web_clip',
        data: _normalizeCapabilityData(fallback),
        fallbackUsed: template != null,
        message: template == null
            ? null
            : '平台剪藏服务未成功，已使用网页兜底整理',
      );
    }
    return CapabilityResult(
      ok: false,
      moduleId: 'generic_web_clip',
      message: template == null
          ? '网页兜底没有抽到正文'
          : '平台剪藏服务未成功，网页兜底也没有抽到正文',
    );
  }

  Future<CapabilityResult> _runImageOcrCapability(String imageUrl) async {
    if (!aiProviderConfigReady(
      baseUrl: _aiBaseUrlController.text,
      model: _aiModelController.text,
      key: _aiKeyController.text,
    )) {
      return const CapabilityResult(
        ok: false,
        moduleId: 'openai-compatible-image-ocr',
        message: '图片 OCR 需要先在设置里配置 AI Provider',
      );
    }
    try {
      final response = await http
          .post(
            openAiCompatibleChatCompletionsUri(_aiBaseUrlController.text),
            headers: {
              'Authorization': 'Bearer ${_aiKeyController.text.trim()}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'model': _aiModelController.text.trim(),
              'temperature': 0,
              'messages': [
                {
                  'role': 'user',
                  'content': [
                    {
                      'type': 'text',
                      'text': '请识别这张图片中的文字，只输出可复制的文字内容。没有文字时简短说明。',
                    },
                    {
                      'type': 'image_url',
                      'image_url': {'url': imageUrl},
                    },
                  ],
                },
              ],
            }),
          )
          .timeout(const Duration(seconds: 45));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await _recordWorkflowDiagnostics([
          WorkflowRunDiagnostic(
            workflowName: '图片 OCR 服务',
            ok: false,
            stage: 'HTTP 请求',
            message:
                'HTTP ${response.statusCode}: ${utf8.decode(response.bodyBytes, allowMalformed: true)}',
            statusCode: response.statusCode,
            createdAt: DateTime.now(),
          ),
        ]);
        return CapabilityResult(
          ok: false,
          moduleId: 'openai-compatible-image-ocr',
          message: '图片 OCR 请求失败：HTTP ${response.statusCode}',
        );
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      final content = decoded is Map<String, dynamic>
          ? chatCompletionMessageContent(decoded)?.trim() ?? ''
          : '';
      if (content.isEmpty) {
        return const CapabilityResult(
          ok: false,
          moduleId: 'openai-compatible-image-ocr',
          message: '图片 OCR 没有返回文字',
        );
      }
      return CapabilityResult(
        ok: true,
        moduleId: 'openai-compatible-image-ocr',
        data: {
          'title': '图片 OCR',
          'content': _markdownFromApiText(content),
          'platform': 'service:image_ocr',
        },
      );
    } catch (error) {
      await _recordWorkflowDiagnostics([
        WorkflowRunDiagnostic(
          workflowName: '图片 OCR 服务',
          ok: false,
          stage: '异常',
          message: error.toString(),
          createdAt: DateTime.now(),
        ),
      ]);
      return CapabilityResult(
        ok: false,
        moduleId: 'openai-compatible-image-ocr',
        message: '图片 OCR 失败：$error',
      );
    }
  }

  Map<String, dynamic> _normalizeCapabilityData(Map<String, dynamic> data) {
    final normalized = Map<String, dynamic>.from(data);
    for (final key in ['content', 'desc', 'markdown', 'summary', 'transcript']) {
      final value = normalized[key];
      if (value is String) normalized[key] = _markdownFromApiText(value);
    }
    return normalized;
  }

  // Legacy-only helper kept for manual Workflows/*.json debugging.
  // ignore: unused_element
  Future<Map<String, dynamic>?> _callSavedWorkflow(
    String input, {
    String inputKind = 'link',
    Map<String, String> variables = const {},
  }) async {
    final diagnostics = <WorkflowRunDiagnostic>[];
    final root = _vault;
    if (root == null) return null;
    final workflowsDir = Directory(p.join(root.path, 'Workflows'));
    final files = sortedWorkflowJsonFiles(workflowsDir);
    final candidates =
        <({File file, ApiWorkflowDraft draft, int specificity})>[];

    for (final file in files) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is! Map) continue;
        final draft = ApiWorkflowDraft.fromJson(
          decoded.map((key, value) => MapEntry(key.toString(), value)),
        );
        if (!workflowMayHandleInput(draft, input, inputKind: inputKind)) {
          continue;
        }
        final specificity = inputKind == 'link'
            ? workflowUrlMatchSpecificity(draft, input)
            : 0;
        candidates.add((file: file, draft: draft, specificity: specificity));
      } catch (error) {
        diagnostics.add(
          WorkflowRunDiagnostic(
            workflowName: p.basenameWithoutExtension(file.path),
            ok: false,
            stage: '配置读取',
            message: error.toString(),
            createdAt: DateTime.now(),
          ),
        );
      }
    }
    candidates.sort((a, b) {
      final bySpecificity = b.specificity.compareTo(a.specificity);
      if (bySpecificity != 0) return bySpecificity;
      final byPriority = a.draft.priority.compareTo(b.draft.priority);
      if (byPriority != 0) return byPriority;
      return a.file.path.compareTo(b.file.path);
    });

    for (final candidate in candidates) {
      final file = candidate.file;
      final draft = candidate.draft;
      try {
        if (draft.endpoint.trim().isEmpty ||
            !draft.endpoint.trim().startsWith(RegExp(r'https?://'))) {
          diagnostics.add(
            _workflowDiagnostic(
              draft,
              ok: false,
              stage: '配置检查',
              message: 'Endpoint 为空或不是 HTTP/HTTPS URL',
            ),
          );
          continue;
        }
        final runtimeChoices = await _confirmWorkflowRuntimeChoices(draft);
        if (runtimeChoices == null) {
          diagnostics.add(
            _workflowDiagnostic(
              draft,
              ok: false,
              stage: '运行时参数',
              message: '用户取消了每次调用选择参数',
            ),
          );
          await _recordWorkflowDiagnostics(diagnostics);
          return null;
        }
        final requestDraft = applyWorkflowRuntimeChoices(draft, runtimeChoices);
        final result = await _requestWorkflow(
          requestDraft,
          input,
          variables: {'input_kind': inputKind, ...variables},
        );
        if (result.statusCode < 200 || result.statusCode >= 300) {
          diagnostics.add(
            _workflowDiagnostic(
              draft,
              ok: false,
              stage: 'HTTP 请求',
              message: 'HTTP ${result.statusCode}: ${result.bodyPreview}',
              statusCode: result.statusCode,
            ),
          );
          continue;
        }
        final responseJson = result.json;
        if (responseJson == null) {
          diagnostics.add(
            _workflowDiagnostic(
              draft,
              ok: false,
              stage: 'JSON 解析',
              message: '返回内容不是 JSON 对象：${result.bodyPreview}',
              statusCode: result.statusCode,
            ),
          );
          continue;
        }
        if (!workflowResponseLooksSuccessful(
          draft,
          responseJson,
          statusCode: result.statusCode,
        )) {
          diagnostics.add(
            _workflowDiagnostic(
              draft,
              ok: false,
              stage: '成功规则',
              message: '返回 JSON 未满足 ${draft.successRule}',
              statusCode: result.statusCode,
            ),
          );
          continue;
        }
        final mapped = mapWorkflowResponse(draft, responseJson);
        if ((mapped['title']?.toString().trim().isNotEmpty ?? false) ||
            (mapped['content']?.toString().trim().isNotEmpty ?? false)) {
          diagnostics.add(
            _workflowDiagnostic(
              draft,
              ok: true,
              stage: '字段映射',
              message: '已命中可用字段',
              statusCode: result.statusCode,
              mappedFields: _diagnosticMappedFields(mapped),
            ),
          );
          await _recordWorkflowDiagnostics(diagnostics);
          return mapped;
        }
        diagnostics.add(
          _workflowDiagnostic(
            draft,
            ok: false,
            stage: '字段映射',
            message: '成功返回但没有抽到标题或正文',
            statusCode: result.statusCode,
            mappedFields: _diagnosticMappedFields(mapped),
          ),
        );
      } catch (error) {
        diagnostics.add(
          WorkflowRunDiagnostic(
            workflowName: p.basenameWithoutExtension(file.path),
            ok: false,
            stage: '异常',
            message: error.toString(),
            createdAt: DateTime.now(),
          ),
        );
        debugPrint('Workflow ${p.basename(file.path)} failed: $error');
      }
    }
    await _recordWorkflowDiagnostics(diagnostics);
    return null;
  }

  WorkflowRunDiagnostic _workflowDiagnostic(
    ApiWorkflowDraft draft, {
    required bool ok,
    required String stage,
    required String message,
    int? statusCode,
    Map<String, String> mappedFields = const {},
  }) {
    return WorkflowRunDiagnostic(
      workflowName: draft.name,
      ok: ok,
      stage: stage,
      message: message,
      statusCode: statusCode,
      mappedFields: mappedFields,
      createdAt: DateTime.now(),
    );
  }

  WorkflowRunDiagnostic _templateDiagnostic(
    ApiTemplate template, {
    required bool ok,
    required String stage,
    required String message,
    int? statusCode,
    Map<String, String> mappedFields = const {},
  }) {
    return WorkflowRunDiagnostic(
      workflowName: template.name,
      ok: ok,
      stage: '内置模板/$stage',
      message: message,
      statusCode: statusCode,
      mappedFields: mappedFields,
      createdAt: DateTime.now(),
    );
  }

  Future<void> _recordWorkflowDiagnostics(
    List<WorkflowRunDiagnostic> diagnostics,
  ) async {
    if (diagnostics.isEmpty) return;
    setState(() {
      _workflowDiagnostics.insertAll(0, diagnostics.reversed);
      if (_workflowDiagnostics.length > 20) {
        _workflowDiagnostics.removeRange(20, _workflowDiagnostics.length);
      }
    });
    final root = _vault;
    if (root == null) return;
    final logFile = uniqueFileCandidate(
      File(
        p.join(
          root.path,
          'Logs',
          '${DateFormat('yyyyMMdd-HHmmss').format(DateTime.now())}-workflow-diagnostics.json',
        ),
      ),
    );
    await logFile.parent.create(recursive: true);
    await logFile.writeAsString(
      const JsonEncoder.withIndent(
        '  ',
      ).convert(diagnostics.map((item) => item.toJson()).toList()),
    );
  }

  Future<WorkflowHttpResult> _requestWorkflow(
    ApiWorkflowDraft draft,
    String inputUrl, {
    Map<String, String> variables = const {},
  }) async {
    final endpoint = draft.endpoint.trim();
    Uri uri;
    if (endpoint.contains('{')) {
      uri = Uri.parse(renderWorkflowEndpoint(endpoint, inputUrl, variables));
    } else {
      final parsed = Uri.parse(endpoint);
      final method = draft.method.toUpperCase();
      final renderedQuery = renderWorkflowQueryParams(
        draft.queryParams,
        inputUrl,
        variables,
      );
      uri = parsed.replace(
        queryParameters: {
          ...parsed.queryParameters,
          if (renderedQuery.isNotEmpty)
            ...renderedQuery
          else if (!_workflowMethodHasBody(method))
            'url': inputUrl,
        },
      );
    }
    final method = draft.method.toUpperCase();
    final client = http.Client();
    late final http.Response response;
    try {
      final attempts = draft.retryCount + 1;
      Object? lastError;
      for (var attempt = 0; attempt < attempts; attempt += 1) {
        try {
          final request = http.Request(method, uri);
          request.headers.addAll(
            draft.headers.map(
              (key, value) => MapEntry(
                key,
                renderWorkflowTemplate(value, inputUrl, variables),
              ),
            ),
          );
          if (_workflowMethodHasBody(method)) {
            request.body = workflowRequestBody(draft, inputUrl, variables);
            if (!_headersContain(request.headers, 'content-type')) {
              request.headers['Content-Type'] = 'application/json';
            }
          }
          final streamed = await client
              .send(request)
              .timeout(Duration(seconds: draft.timeoutSeconds));
          response = await http.Response.fromStream(streamed);
          if (response.statusCode < 500 || attempt == attempts - 1) {
            lastError = null;
            break;
          }
        } catch (error) {
          lastError = error;
          if (attempt == attempts - 1) rethrow;
          await Future<void>.delayed(
            Duration(milliseconds: 350 * (attempt + 1)),
          );
        }
      }
      if (lastError != null) throw lastError;
    } finally {
      client.close();
    }
    final body = utf8.decode(response.bodyBytes);
    Map<String, dynamic>? json;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic>) {
        json = decoded;
      } else if (decoded is Map) {
        json = decoded.map((key, value) => MapEntry(key.toString(), value));
      }
    } catch (_) {
      json = null;
    }
    return WorkflowHttpResult(
      statusCode: response.statusCode,
      bodyPreview: body.length > 500 ? '${body.substring(0, 500)}...' : body,
      json: json,
    );
  }

  Future<Map<String, String>?> _confirmWorkflowRuntimeChoices(
    ApiWorkflowDraft draft,
  ) async {
    return showWorkflowRuntimeChoiceDialog(context, draft);
  }

  Future<ApiTestResult> _testApiTemplate(
    ApiTemplate template,
    String url,
  ) async {
    if (url.trim().isEmpty) {
      return const ApiTestResult(
        ok: false,
        message: '请输入测试链接',
        mapped: {},
        previewJson: '',
      );
    }
    if (_apiIdController.text.trim().isEmpty ||
        _apiKeyController.text.trim().isEmpty) {
      return const ApiTestResult(
        ok: false,
        message: '请先在设置里保存接口盒子 ID 和 KEY',
        mapped: {},
        previewJson: '',
      );
    }

    try {
      final uri = Uri.parse(template.endpoint).replace(
        queryParameters: {
          'id': _apiIdController.text.trim(),
          'key': _apiKeyController.text.trim(),
          'url': url.trim().replaceAll('&', '<>'),
        },
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 20));
      final data =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final encoder = const JsonEncoder.withIndent('  ');
      final mapped = <String, String>{
        'title': _valueAt(data, ['title', 'data.title']) ?? '未命中',
        'content': _valueAt(data, ['desc', 'content', 'data.content']) ?? '未命中',
        'author':
            _valueAt(data, ['nickname', 'author', 'data.author']) ?? '未命中',
        'images': _extractImageUrls(data).take(3).join('\n'),
        'video': _extractVideoUrls(data).take(2).join('\n'),
      }..removeWhere((_, value) => value.trim().isEmpty);
      final ok = apiTemplateResponseLooksSuccessful(
        template,
        data,
        statusCode: response.statusCode,
      );
      final prettyJson = encoder.convert(data);
      final previewJson = prettyJson.length > 3200
          ? '${prettyJson.substring(0, 3200)}\n...'
          : prettyJson;
      return ApiTestResult(
        ok: ok,
        message: ok ? '测试成功' : '测试失败：${data['msg'] ?? template.successRule}',
        mapped: mapped,
        previewJson: previewJson,
        suggestedFields: inferApiFieldMappings(data),
      );
    } catch (error) {
      return ApiTestResult(
        ok: false,
        message: '请求失败：$error',
        mapped: const {},
        previewJson: '',
      );
    }
  }

  Future<ApiTestResult> _testWorkflowDraft(
    ApiWorkflowDraft draft,
    String input,
  ) async {
    final trimmedInput = input.trim();
    if (trimmedInput.isEmpty) {
      return const ApiTestResult(
        ok: false,
        message: '请输入测试链接或附件 URL',
        mapped: {},
        previewJson: '',
      );
    }
    if (draft.endpoint.trim().isEmpty ||
        !draft.endpoint.trim().startsWith(RegExp(r'https?://'))) {
      return const ApiTestResult(
        ok: false,
        message: 'Endpoint 为空或不是 HTTP/HTTPS URL',
        mapped: {},
        previewJson: '',
      );
    }

    try {
      final inputKind = draft.inputKinds.isEmpty
          ? 'link'
          : draft.inputKinds.first;
      final result = await _requestWorkflow(
        draft,
        trimmedInput,
        variables: workflowInputVariables(
          input: trimmedInput,
          inputKind: inputKind,
        ),
      );
      final responseJson = result.json;
      final pretty = responseJson == null
          ? result.bodyPreview
          : const JsonEncoder.withIndent('  ').convert(responseJson);
      final preview = pretty.length > 4200
          ? '${pretty.substring(0, 4200)}\n...'
          : pretty;
      if (result.statusCode < 200 || result.statusCode >= 300) {
        return ApiTestResult(
          ok: false,
          message: 'HTTP ${result.statusCode}',
          mapped: const {},
          previewJson: preview,
        );
      }
      if (responseJson == null) {
        return ApiTestResult(
          ok: false,
          message: 'HTTP ${result.statusCode}，但返回内容不是 JSON 对象',
          mapped: const {},
          previewJson: preview,
        );
      }
      final mapped = mapWorkflowResponse(draft, responseJson);
      final suggestedFields = inferApiFieldMappings(responseJson);
      final ok = workflowResponseLooksSuccessful(
        draft,
        responseJson,
        statusCode: result.statusCode,
      );
      return ApiTestResult(
        ok: ok,
        message: ok
            ? '测试成功 · HTTP ${result.statusCode}'
            : 'HTTP ${result.statusCode}，未满足成功规则：${draft.successRule}',
        mapped: workflowMappedPreview(mapped),
        previewJson: preview,
        suggestedFields: suggestedFields,
      );
    } catch (error) {
      return ApiTestResult(
        ok: false,
        message: '请求失败：$error',
        mapped: const {},
        previewJson: '',
      );
    }
  }

  Future<void> _saveWorkflowDraft(ApiWorkflowDraft draft) async {
    final root = _vault;
    if (root == null) return;
    final file = uniqueFileCandidate(
      File(p.join(root.path, 'Workflows', workflowDraftFileName(draft))),
    );
    await file.parent.create(recursive: true);
    await file.writeAsString(draft.prettyJson());
    await _loadSavedWorkflows();
    setState(
      () => _status = '工作流已保存到 ${p.relative(file.path, from: root.path)}',
    );
    _showSnack('工作流配置已保存');
  }

  Future<void> _updateWorkflowDraft(
    SavedWorkflow workflow,
    ApiWorkflowDraft draft,
  ) async {
    final file = File(workflow.path);
    await file.parent.create(recursive: true);
    await file.writeAsString(draft.prettyJson());
    await _loadSavedWorkflows();
    setState(() => _status = '工作流已更新');
    _showSnack('工作流配置已更新');
  }

  Future<void> _setWorkflowEnabled(SavedWorkflow workflow, bool enabled) async {
    final file = File(workflow.path);
    if (enabled && !workflow.draft.testPassed) {
      _showSnack('请先测试通过，再启用该工作流');
      return;
    }
    final updated = workflow.draft.copyWith(enabled: enabled);
    await file.writeAsString(updated.prettyJson());
    await _loadSavedWorkflows();
    setState(() {
      _status = enabled ? '工作流已启用' : '工作流已停用';
    });
    _showSnack(enabled ? '工作流已启用' : '工作流已停用');
  }

  Future<void> _setWorkflowPriority(SavedWorkflow workflow, int delta) async {
    final sameType =
        _savedWorkflows
            .where(
              (item) => item.draft.primaryType == workflow.draft.primaryType,
            )
            .toList()
          ..sort(_compareSavedWorkflowPriority);
    final index = sameType.indexWhere((item) => item.path == workflow.path);
    if (index < 0) return;
    final next = index + delta;
    if (next < 0 || next >= sameType.length) return;
    final item = sameType.removeAt(index);
    sameType.insert(next, item);
    for (var i = 0; i < sameType.length; i += 1) {
      final current = sameType[i];
      final updated = current.draft.copyWith(priority: i + 1);
      await File(current.path).writeAsString(updated.prettyJson());
    }
    await _loadSavedWorkflows();
    setState(() => _status = '工作流优先级已更新');
    _showSnack('工作流优先级已更新');
  }

  Future<void> _duplicateWorkflow(SavedWorkflow workflow) async {
    final copy = workflow.draft.copyWith(
      name: '${workflow.draft.name} 副本',
      enabled: false,
      testPassed: false,
    );
    await _saveWorkflowDraft(copy);
    setState(() => _status = '工作流已复制为草稿');
    _showSnack('工作流已复制为草稿，测试通过后才能启用');
  }

  Future<void> _deleteWorkflow(SavedWorkflow workflow) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('删除工作流？'),
        content: Text('将删除“${workflow.draft.name}”。这不会影响已经生成的笔记，但之后不会再调用该工作流。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(backgroundColor: _rust),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final file = File(workflow.path);
    if (await file.exists()) {
      await file.delete();
    }
    await _loadSavedWorkflows();
    setState(() => _status = '工作流已删除');
    _showSnack('工作流已删除');
  }

  Future<AiEnhancement> _enhanceWithAi(
    String content, {
    bool forceRemote = false,
  }) async {
    if (!_autoEnhanceWithAi && !forceRemote) {
      return AiEnhancement(
        summary: _summarize(content),
        tags: _autoTags('', content),
        source: AiEnhancementSource.localFallback,
        diagnostic: '自动 AI 整理已关闭',
      );
    }
    final baseUrl = _aiBaseUrlController.text.trim();
    final model = _aiModelController.text.trim();
    final key = _aiKeyController.text.trim();
    if (!aiProviderConfigReady(baseUrl: baseUrl, model: model, key: key)) {
      return AiEnhancement(
        summary: _summarize(content),
        tags: _autoTags('', content),
        source: AiEnhancementSource.localFallback,
        diagnostic: 'AI Provider 未配置',
      );
    }

    try {
      return await _requestAiEnhancementRemote(
        content: content,
        baseUrl: baseUrl,
        model: model,
        key: key,
      );
    } catch (error) {
      return AiEnhancement(
        summary: _summarize(content),
        tags: _autoTags('', content),
        source: AiEnhancementSource.localFallback,
        diagnostic: readableTaskError(error),
      );
    }
  }

  Future<AiEnhancement> _requestAiEnhancementRemote({
    required String content,
    required String baseUrl,
    required String model,
    required String key,
  }) async {
    final uri = openAiCompatibleChatCompletionsUri(baseUrl);
    final response = await http
        .post(
          uri,
          headers: {
            'Authorization': 'Bearer $key',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'model': model,
            'messages': [
              {
                'role': 'system',
                'content':
                    '你是 mdAll 的笔记整理助手。只返回 JSON，不要 Markdown，不要解释。格式：{"title":"优化后的短标题","summary":"一句话摘要","category":"一级分类","tags":["标签1","标签2"]}。标题不超过 28 个中文字符，分类 2 到 6 个字，标签 3 到 6 个，短中文词。',
              },
              {
                'role': 'user',
                'content': content.length > 6000
                    ? content.substring(0, 6000)
                    : content,
              },
            ],
            'temperature': 0.2,
          }),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('AI HTTP ${response.statusCode}');
    }
    final decoded =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final message = chatCompletionMessageContent(decoded);
    if (message == null || message.trim().isEmpty) {
      throw Exception('AI 返回为空');
    }
    final jsonText =
        RegExp(r'\{[\s\S]*\}').firstMatch(message)?.group(0) ?? message;
    final result = jsonDecode(jsonText) as Map<String, dynamic>;
    final tags =
        (result['tags'] as List?)
            ?.whereType<String>()
            .where((tag) => tag.trim().isNotEmpty)
            .take(8)
            .toList() ??
        <String>[];
    final summary = result['summary']?.toString().trim();
    final title = result['title']?.toString().trim() ?? '';
    final category = result['category']?.toString().trim() ?? '';
    return AiEnhancement(
      title: title.length > 40 ? title.substring(0, 40) : title,
      summary: summary == null || summary.isEmpty
          ? _summarize(content)
          : summary,
      tags: tags,
      category: category.length > 18 ? category.substring(0, 18) : category,
      source: AiEnhancementSource.remoteAi,
    );
  }

  Future<void> _debugWorkflowDiagnosticsWithAi([
    WorkflowRunDiagnostic? diagnostic,
  ]) async {
    if (_workflowDiagnostics.isEmpty && diagnostic == null) {
      _showSnack('暂无工作流诊断记录');
      return;
    }
    final diagnostics = diagnostic == null
        ? _workflowDiagnostics.take(5).toList()
        : [diagnostic];
    final adviceKey = diagnostic == null
        ? 'recent:${diagnostics.map(workflowDiagnosticIdentity).join('|')}'
        : workflowDiagnosticIdentity(diagnostic);
    setState(() {
      _debuggingWorkflow = true;
      _status = '正在分析工作流错误';
      _workflowDebugAdviceKey = adviceKey;
    });
    try {
      final advice = await _requestWorkflowDebugAdvice(diagnostics);
      setState(() {
        _workflowDebugAdvice = advice;
        _workflowDebugAdviceKey = adviceKey;
        _status = '工作流诊断建议已生成';
      });
    } finally {
      setState(() => _debuggingWorkflow = false);
    }
  }

  Future<String> _requestWorkflowDebugAdvice(
    List<WorkflowRunDiagnostic> diagnostics,
  ) async {
    final baseUrl = _aiBaseUrlController.text.trim();
    final model = _aiModelController.text.trim();
    final key = _aiKeyController.text.trim();
    final fallback = localWorkflowDebugAdvice(diagnostics);
    if (baseUrl.isEmpty || model.isEmpty || key.isEmpty) return fallback;
    try {
      final uri = openAiCompatibleChatCompletionsUri(baseUrl);
      final response = await http
          .post(
            uri,
            headers: {
              'Authorization': 'Bearer $key',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'model': model,
              'messages': [
                {
                  'role': 'system',
                  'content':
                      '你是 mdAll 的 API 工作流调试助手。根据诊断日志给出 3 到 5 条短中文建议。不要泛泛解释，只指出最可能的原因和下一步检查。输出纯文本。',
                },
                {
                  'role': 'user',
                  'content': buildWorkflowDebugPrompt(diagnostics),
                },
              ],
              'temperature': 0.2,
            }),
          )
          .timeout(const Duration(seconds: 25));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return fallback;
      }
      final decoded =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final choices = decoded['choices'];
      if (choices is List && choices.isNotEmpty) {
        final first = choices.first;
        if (first is Map && first['message'] is Map) {
          final content = (first['message'] as Map)['content']?.toString();
          if (content != null && content.trim().isNotEmpty) {
            return content.trim();
          }
        }
      }
      return fallback;
    } catch (_) {
      return fallback;
    }
  }

  Future<ApiWorkflowDraft> _inferWorkflowDraftWithAi({
    required String name,
    required String endpoint,
    required String source,
    ApiWorkflowDraft? baseDraft,
  }) async {
    final localDraft = baseDraft == null
        ? inferApiWorkflowDraft(name: name, endpoint: endpoint, source: source)
        : applyLocalWorkflowRevision(baseDraft, source);
    final baseUrl = _aiBaseUrlController.text.trim();
    final model = _aiModelController.text.trim();
    final key = _aiKeyController.text.trim();
    if (baseUrl.isEmpty || model.isEmpty || key.isEmpty) return localDraft;
    final uri = openAiCompatibleChatCompletionsUri(baseUrl);
    final userPrompt = buildWorkflowDraftAiPrompt(
      source: source,
      localDraft: localDraft,
    );
    for (final mode in AiWorkflowResponseFormatMode.values) {
      try {
        final response = await http
            .post(
              uri,
              headers: {
                'Authorization': 'Bearer $key',
                'Content-Type': 'application/json',
              },
              body: jsonEncode(
                buildWorkflowDraftAiRequestBody(
                  model: model,
                  userPrompt: userPrompt,
                  responseFormatMode: mode,
                ),
              ),
            )
            .timeout(const Duration(seconds: 30));
        if (response.statusCode < 200 || response.statusCode >= 300) {
          continue;
        }
        final decoded =
            jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final content = chatCompletionMessageContent(decoded);
        if (content == null || content.trim().isEmpty) continue;
        return parseAiWorkflowDraft(content: content, fallback: localDraft);
      } catch (_) {
        continue;
      }
    }
    return localDraft;
  }

  Future<void> _testAiProvider() async {
    final settingsSaved = await _flushSettingsAutoSave();
    if (!settingsSaved) {
      _showSnack('安全存储不可用，已用当前输入测试 AI：${_secureStorageErrorSummary()}');
    }
    final baseUrl = _aiBaseUrlController.text.trim();
    final model = _aiModelController.text.trim();
    final key = _aiKeyController.text.trim();
    if (!aiProviderConfigReady(baseUrl: baseUrl, model: model, key: key)) {
      final message = aiProviderLocalFallbackNotice();
      setState(() {
        _lastAiTestMessage = message;
        _status = message;
      });
      _showSnack(message);
      return;
    }
    setState(() {
      _busy = true;
      _status = '正在测试 AI Provider';
    });
    _showSnack('正在测试 AI Provider');
    try {
      final startedAt = DateTime.now();
      final result = await _requestAiEnhancementRemote(
        content: 'mdAll 是一个把网页、文件、录音和社交平台内容整理成 Markdown 的本地优先工具。',
        baseUrl: baseUrl,
        model: model,
        key: key,
      );
      final elapsed = DateTime.now().difference(startedAt).inMilliseconds;
      final message =
          '${aiProviderRemoteSuccessNotice(result)} · 模型：$model · ${elapsed}ms';
      setState(() {
        _lastAiTestMessage = message;
        _status = message;
      });
      _showSnack(message);
    } catch (error) {
      final message = aiProviderRemoteFailureNotice(error);
      setState(() {
        _lastAiTestMessage = message;
        _status = message;
      });
      _showSnack(message);
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _testS3Provider() async {
    final settingsSaved = await _flushSettingsAutoSave();
    if (!settingsSaved) {
      _showSnack('安全存储不可用，已用当前输入测试 S3：${_secureStorageErrorSummary()}');
    }
    final missingFields = missingS3ConfigFields(
      endpoint: _s3EndpointController.text,
      bucket: _s3BucketController.text,
      accessKey: _s3AccessKeyController.text,
      secretKey: _s3SecretKeyController.text,
    );
    if (missingFields.isNotEmpty) {
      final message = s3LocalFallbackNotice(missingFields);
      setState(() {
        _lastS3TestMessage = message;
        _lastS3TestUrl = null;
        _status = message;
      });
      _showSnack(message);
      return;
    }
    setState(() {
      _busy = true;
      _status = '正在测试 S3 上传';
    });
    _showSnack('正在测试 S3 上传');
    try {
      final root = _vault ?? await getApplicationDocumentsDirectory();
      final probe = File(
        p.join(
          root.path,
          'Attachments',
          '${DateFormat('yyyyMMdd-HHmmss').format(DateTime.now())}-s3-probe.md',
        ),
      );
      await probe.parent.create(recursive: true);
      await probe.writeAsString(
        '# mdAll S3 probe\n\n${DateTime.now().toIso8601String()}\n',
      );
      final uploaded = await _uploadAttachmentIfConfigured(
        probe,
        showFailureSnack: false,
      );
      if (!isRemoteAttachmentLink(uploaded)) {
        throw Exception('上传未返回远程链接');
      }
      await Clipboard.setData(ClipboardData(text: uploaded));
      final message = s3RemoteSuccessNotice(uploaded);
      setState(() {
        _lastS3TestUrl = uploaded;
        _lastS3TestMessage = message;
        _status = message;
      });
      _showSnack(message);
    } catch (error) {
      final message = s3RemoteFailureNotice(error);
      setState(() {
        _lastS3TestUrl = null;
        _lastS3TestMessage = message;
        _status = message;
      });
      _showSnack(message);
    } finally {
      setState(() => _busy = false);
    }
  }

  bool get _hasS3Config => s3ConfigReady(
    endpoint: _s3EndpointController.text,
    bucket: _s3BucketController.text,
    accessKey: _s3AccessKeyController.text,
    secretKey: _s3SecretKeyController.text,
  );

  Future<void> _requestCorePermissions() async {
    setState(() {
      _busy = true;
      _status = '正在请求权限';
    });
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await Permission.microphone.request();
        await [
          Permission.photos,
          Permission.videos,
          Permission.audio,
          Permission.storage,
        ].request();
      } else {
        await _recorder.hasPermission().timeout(
          const Duration(seconds: 8),
          onTimeout: () => false,
        );
      }
      final summary = await _permissionSummary();
      setState(() {
        _permissionStatus = summary;
        _status = '权限请求完成';
      });
      _showSnack(summary);
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _refreshPermissionStatus() async {
    final summary = await _permissionSummary();
    if (!mounted) {
      _permissionStatus = summary;
      return;
    }
    setState(() => _permissionStatus = summary);
  }

  Future<String> _permissionSummary() async {
    final parts = <String>[];
    if (defaultTargetPlatform == TargetPlatform.android) {
      parts.add(
        '麦克风：${permissionStatusLabel(await Permission.microphone.status)}',
      );
      parts.add('图片：${permissionStatusLabel(await Permission.photos.status)}');
      parts.add('视频：${permissionStatusLabel(await Permission.videos.status)}');
      parts.add('音频：${permissionStatusLabel(await Permission.audio.status)}');
      parts.add('文件：系统文件选择器按需授权');
    } else {
      parts.add('麦克风：首次录音或检查权限时由系统确认');
      parts.add('文件：通过系统文件选择器按需授权');
    }
    return parts.join(' · ');
  }

  Future<void> _captureClipboard() async {
    final payload = await _readClipboardPayload();
    if (!clipboardPayloadHasContent(payload)) {
      _showSnack('剪贴板里没有可整理的文字、图片或附件');
      return;
    }
    final filePaths = clipboardPayloadFilePaths(payload);
    final text = normalizeSharedText(clipboardPayloadTextItems(payload));
    if (filePaths.isNotEmpty) {
      await _importFilePaths(
        filePaths,
        source: 'clipboard',
        sourceUrl: 'mdall://clipboard',
      );
    }
    if (text.isNotEmpty) {
      _linkController.text = text;
      await _captureText(presetText: text);
    }
    _showSnack(
      clipboardCaptureResultNotice(text: text, fileCount: filePaths.length),
    );
  }

  Future<Map<String, dynamic>> _readClipboardPayload() async {
    if (defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.android) {
      try {
        final payload = await _clipboardChannel
            .invokeMapMethod<String, dynamic>('readClipboard');
        if (payload != null) return payload;
      } catch (error) {
        debugPrint('Native clipboard read failed: $error');
      }
    }
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    return {
      'texts': [if (data?.text?.trim().isNotEmpty == true) data!.text!.trim()],
      'files': const <String>[],
    };
  }

  Future<void> _captureWebClip() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final url = webClipUrlCandidate(
      typedText: _linkController.text,
      clipboardText: data?.text ?? '',
    );
    if (url == null) {
      _showSnack('请输入或复制网页链接后再剪藏');
      return;
    }
    _linkController.text = url;
    await _captureText(presetText: url);
  }

  Future<void> _setupIncomingShares() async {
    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }

    try {
      final initial = await ReceiveSharingIntent.instance.getInitialMedia();
      if (initial.isNotEmpty) {
        await _handleSharedMedia(initial);
        await ReceiveSharingIntent.instance.reset();
      }
      _sharingSubscription = ReceiveSharingIntent.instance
          .getMediaStream()
          .listen((items) => _handleSharedMedia(items));
    } catch (error) {
      debugPrint('Incoming share setup failed: $error');
    }
  }

  Future<void> _setupIncomingProcessText() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final text = await _processTextChannel.invokeMethod<String>(
        'takeInitialText',
      );
      final normalized = normalizeSharedText([text ?? '']);
      if (normalized.isEmpty) return;
      _linkController.text = normalized;
      await _captureText(presetText: normalized);
    } catch (error) {
      debugPrint('Android process text setup failed: $error');
    }
  }

  Future<void> _handleSharedMedia(List<SharedMediaFile> items) async {
    if (items.isEmpty) return;
    final sourceUrl = androidShareSourceUrl(_uuid.v4());
    final textItems = sharedMediaTextItems(items);
    final text = normalizeSharedText(sharedTextContentItems(textItems));
    if (text.isNotEmpty) {
      _linkController.text = text;
      await _captureText(presetText: _linkController.text);
    }

    final filePaths = [
      ...sharedTextFilePaths(textItems),
      ...sharedMediaFilePaths(items),
    ];
    if (filePaths.isNotEmpty) {
      await _importFilePaths(
        filePaths,
        source: 'android_share',
        sourceUrl: sourceUrl,
      );
    }
  }

  Future<void> _toggleRecording() async {
    if (_isRecording) {
      await _stopRecording();
    } else {
      await _startRecording();
    }
  }

  Future<void> _startRecording() async {
    final root = _vault;
    if (root == null) return;
    final hasPermission = await _recorder.hasPermission();
    if (!hasPermission) {
      _showSnack('需要麦克风权限才能录音');
      return;
    }

    final startedAt = DateTime.now();
    final file = File(
      p.join(
        root.path,
        'Audio',
        '${DateFormat('yyyyMMdd-HHmmss').format(startedAt)}-recording.m4a',
      ),
    );
    await file.parent.create(recursive: true);
    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 96000,
        sampleRate: 44100,
        numChannels: 1,
        noiseSuppress: true,
        echoCancel: true,
      ),
      path: file.path,
    );
    setState(() {
      _isRecording = true;
      _recordingStartedAt = startedAt;
      _recordingPath = file.path;
      _status = '正在录音';
    });
  }

  Future<void> _stopRecording() async {
    final stoppedPath = await _recorder.stop();
    final path = stoppedPath ?? _recordingPath;
    final startedAt = _recordingStartedAt ?? DateTime.now();
    setState(() {
      _isRecording = false;
      _status = '正在保存录音';
    });
    if (path == null) {
      _showSnack('录音没有生成文件');
      return;
    }

    final file = File(path);
    if (!file.existsSync()) {
      _showSnack('录音文件不存在');
      return;
    }
    final choice = await _confirmFileCapturePreflight([file.path]);
    if (choice == CapturePreflightChoice.cancel) {
      try {
        await file.delete();
      } catch (_) {}
      setState(() => _status = '已取消录音保存');
      _showSnack('已取消录音，没有写入 Markdown、上传 S3 或调用 API');
      return;
    }
    if (choice == CapturePreflightChoice.process &&
        !await _ensureWorkflowConfigured(inputKind: 'audio', action: '录音转文字')) {
      setState(() => _status = '录音转文字已取消');
      return;
    }
    await _runProcessingTask(
      label: '录音转 Markdown',
      kind: 'recording',
      payload: file.path,
      filePaths: [file.path],
      action: () => _processStoppedRecording(
        file,
        startedAt,
        extractText: choice == CapturePreflightChoice.process,
      ),
    );
  }

  Future<void> _processStoppedRecording(
    File file,
    DateTime startedAt, {
    bool extractText = true,
  }) async {
    final duration = DateTime.now().difference(startedAt);
    final attachmentUrl = await _uploadAttachmentIfConfigured(file);
    final workflowExtracted = extractText
        ? await _extractFileWithSavedWorkflow(file, attachmentUrl)
        : null;
    final title = '录音 ${DateFormat('MM-dd HH:mm').format(startedAt)}';
    final content = workflowExtracted == null
        ? '这是一段在 mdAll 中录制的音频，时长约 ${duration.inSeconds} 秒。音频已保存为附件；配置转写 API 后可继续生成逐字稿。'
        : '${workflowExtracted.markdownSection}\n\n## 原始音频\n\n时长约 ${duration.inSeconds} 秒，原始录音已保存为附件。';
    final fallbackTags = workflowExtracted == null
        ? const ['录音', '音频', '待转写']
        : ['录音', '音频', '已转写', ...workflowExtracted.tags];
    final markdown = await _buildMarkdown(
      title: title,
      sourceUrl: '',
      platform: 'audio_recording',
      contentType: 'audio_recording',
      author: '',
      content: content,
      summary: workflowExtracted == null
          ? '录音已保存，可继续上传、转写、编辑和分享。'
          : _summarize(workflowExtracted.markdownSection),
      tags: fallbackTags,
      attachments: [attachmentUrl],
    );
    final saved = await _saveMarkdown('Audio', title, markdown);
    await _prepareAiReviewForSavedNote(
      file: saved,
      content: content,
      fallbackTitle: title,
      fallbackTags: fallbackTags,
    );
  }

  Future<void> _pickFiles() async {
    final result = await openFiles();
    if (result.isEmpty) return;
    await _importFilePaths(result.map((file) => file.path).toList());
  }

  Future<void> _capturePhoto() async {
    try {
      final image = await _imagePicker.pickImage(
        source: ImageSource.camera,
        imageQuality: 92,
      );
      if (image == null) return;
      await _importFilePaths([image.path], source: 'camera');
    } catch (error) {
      _showSnack('拍照导入失败：$error');
    }
  }

  Future<String?> localPathForImportedItem(String path) async {
    final trimmed = path.trim();
    if (trimmed.isEmpty) return null;
    if (defaultTargetPlatform == TargetPlatform.android &&
        isAndroidSharePath(trimmed)) {
      try {
        final copied = await _processTextChannel.invokeMethod<String>(
          'copySharedUri',
          {'uri': androidShareImportUri(trimmed)},
        );
        if (copied?.trim().isEmpty == false) return copied!.trim();
      } catch (error) {
        debugPrint('Failed to copy Android shared file: $error');
      }
      return trimmed.startsWith('content://') ? null : trimmed;
    }
    if (trimmed.startsWith('content://')) return null;
    return trimmed;
  }

  Future<void> _importFilePaths(
    List<String> paths, {
    String source = 'file',
    String sourceUrl = '',
    bool enqueue = true,
    bool? forceExtractText,
  }) async {
    if (enqueue) {
      final canExtract = capturePreflightFilesCanExtractText(paths);
      final choice = await _confirmFileCapturePreflight(paths);
      if (choice == CapturePreflightChoice.cancel) {
        _showSnack('已取消导入，没有写入本地或上传 S3');
        return;
      }
      if (choice == CapturePreflightChoice.process &&
          !await _ensureImportWorkflowsConfigured(paths)) {
        return;
      }
      await _runProcessingTask(
        label: taskLabelForFiles(paths),
        kind: 'files',
        filePaths: paths,
        payload: source,
        action: () => _importFilePaths(
          paths,
          source: source,
          sourceUrl: sourceUrl,
          enqueue: false,
          forceExtractText:
              canExtract && choice == CapturePreflightChoice.process,
        ),
      );
      return;
    }
    final root = _vault;
    if (root == null) return;
    final attachments = <String>[];
    final extractedSections = <String>[];
    final tags = <String>{'文件', '附件'};
    final importedKinds = <String>{};
    var extractedCount = 0;
    var skippedCount = 0;
    for (final path in paths) {
      final localPath = await localPathForImportedItem(path);
      if (localPath == null) {
        skippedCount += 1;
        continue;
      }
      final source = File(localPath);
      if (!source.existsSync()) {
        skippedCount += 1;
        continue;
      }
      final target = uniqueFileCandidate(
        File(
          p.join(
            root.path,
            importedAttachmentVaultFolder(localPath),
            '${DateFormat('yyyyMMdd-HHmmss').format(DateTime.now())}-${safeAttachmentFileName(localPath)}',
          ),
        ),
      );
      try {
        await target.parent.create(recursive: true);
        await source.copy(target.path);
        final attachmentUrl = await _uploadAttachmentIfConfigured(target);
        attachments.add(attachmentUrl);
        final inputKind = workflowInputKindForFilePath(target.path);
        importedKinds.add(inputKind);
        final shouldExtract =
            forceExtractText ?? _shouldAutoExtractImportedFile(inputKind);
        if (shouldExtract) {
          final extracted =
              await _extractFileWithSavedWorkflow(target, attachmentUrl) ??
              await extractMarkdownFromLocalFile(target);
          extractedSections.add(extracted.markdownSection);
          if (!extracted.tags.contains('待处理')) {
            extractedCount += 1;
          }
          tags.addAll(extracted.tags);
        } else {
          tags.add('仅附件');
        }
      } catch (error) {
        debugPrint('Failed to import file "$localPath": $error');
        skippedCount += 1;
      }
    }
    if (attachments.isEmpty) {
      final message = importedFilesResultNotice(
        attachmentCount: 0,
        extractedCount: 0,
        skippedCount: skippedCount,
        autoExtractText: _autoExtractImportedText,
      );
      setState(() => _status = message);
      _showSnack(message);
      return;
    }
    final fallbackTitle = importedFilesNoteTitle(paths);
    final content = importedFilesMarkdownContent(
      extractedSections: extractedSections,
      autoExtractText: _autoExtractImportedText,
    );
    final fallbackSummary = importedFilesSummaryFallback(
      attachmentCount: attachments.length,
      extractedCount: extractedCount,
      autoExtractText: _autoExtractImportedText,
    );
    final fallbackTags = tags.toList();
    final title = fallbackTitle;
    final markdown = await _buildMarkdown(
      title: title,
      sourceUrl: sourceUrl,
      platform: source,
      contentType: importedFilesContentType(importedKinds),
      author: '',
      content: content,
      summary: fallbackSummary,
      tags: fallbackTags,
      attachments: attachments,
    );
    final saved = await _saveMarkdown('Documents', title, markdown);
    await _prepareAiReviewForSavedNote(
      file: saved,
      content: content,
      fallbackTitle: title,
      fallbackTags: fallbackTags,
    );
    final message = importedFilesResultNotice(
      attachmentCount: attachments.length,
      extractedCount: extractedCount,
      skippedCount: skippedCount,
      autoExtractText: _autoExtractImportedText,
    );
    setState(() => _status = message);
    _showSnack(message);
  }

  bool _shouldAutoExtractImportedFile(String inputKind) {
    return shouldAutoExtractImportedKind(
      inputKind: inputKind,
      master: _autoExtractImportedText,
      images: _autoOcrImages,
      audio: _autoTranscribeAudio,
      video: _autoTranscribeVideo,
      documents: _autoParseDocuments,
    );
  }

  Future<bool> _ensureImportWorkflowsConfigured(List<String> paths) async {
    final requiredKinds = paths
        .map(workflowInputKindForFilePath)
        .map(normalizedWorkflowInputKind)
        .where((kind) => const {'image', 'audio', 'video'}.contains(kind))
        .toSet();
    for (final kind in requiredKinds) {
      final ok = await _ensureWorkflowConfigured(
        inputKind: kind,
        action: '${workflowInputKindLabel(kind)}转文字',
      );
      if (!ok) return false;
    }
    return true;
  }

  Future<void> _runProcessingTask({
    required String label,
    required String kind,
    required Future<void> Function() action,
    String payload = '',
    List<String> filePaths = const [],
  }) async {
    final completer = Completer<void>();
    final task = ProcessingTask(
      id: _uuid.v4(),
      label: label,
      kind: kind,
      payload: payload,
      filePaths: List.unmodifiable(filePaths),
      createdAt: DateTime.now(),
    );
    setState(() {
      _tasks.insert(0, task);
      _status = '$label 已加入队列';
    });
    _taskQueue.add(
      _QueuedProcessingTask(task: task, action: action, completer: completer),
    );
    unawaited(_drainProcessingQueue());
    return completer.future;
  }

  Future<void> _drainProcessingQueue() async {
    if (_processingTaskQueue) return;
    _processingTaskQueue = true;
    try {
      while (_taskQueue.isNotEmpty) {
        final queued = _taskQueue.removeAt(0);
        _updateTask(
          queued.task.id,
          status: ProcessingTaskStatus.running,
          error: null,
        );
        try {
          await queued.action();
          _updateTask(
            queued.task.id,
            status: ProcessingTaskStatus.succeeded,
            error: null,
            completedAt: DateTime.now(),
          );
          if (!queued.completer.isCompleted) {
            queued.completer.complete();
          }
        } catch (error) {
          _updateTask(
            queued.task.id,
            status: ProcessingTaskStatus.failed,
            error: readableTaskError(error),
            completedAt: DateTime.now(),
          );
          if (!queued.completer.isCompleted) {
            queued.completer.complete();
          }
        }
      }
    } finally {
      _processingTaskQueue = false;
      if (_taskQueue.isNotEmpty) {
        unawaited(_drainProcessingQueue());
      }
    }
  }

  void _updateTask(
    String id, {
    required ProcessingTaskStatus status,
    String? error,
    DateTime? completedAt,
  }) {
    if (!mounted) return;
    final index = _tasks.indexWhere((task) => task.id == id);
    if (index == -1) return;
    setState(() {
      _tasks[index] = _tasks[index].copyWith(
        status: status,
        error: error,
        completedAt: completedAt,
      );
      _status = taskStatusNotice(_tasks[index]);
    });
  }

  Future<void> _retryTask(ProcessingTask task) async {
    if (task.status != ProcessingTaskStatus.failed) return;
    if (task.kind == 'text') {
      await _captureText(presetText: task.payload);
      return;
    }
    if (task.kind == 'files') {
      await _importFilePaths(task.filePaths, source: task.payload);
      return;
    }
    if (task.kind == 'recording' && task.filePaths.isNotEmpty) {
      final file = File(task.filePaths.first);
      if (!file.existsSync()) {
        _showSnack('录音文件不存在，无法重试');
        return;
      }
      await _runProcessingTask(
        label: '录音转 Markdown',
        kind: 'recording',
        payload: file.path,
        filePaths: [file.path],
        action: () => _processStoppedRecording(file, task.createdAt),
      );
      return;
    }
    _showSnack('这个任务暂时不能自动重试');
  }

  Future<ImportedDocumentContent?> _extractFileWithSavedWorkflow(
    File file,
    String attachmentUrl,
  ) async {
    final inputKind = workflowInputKindForFilePath(file.path);
    final type = switch (normalizedWorkflowInputKind(inputKind)) {
      'image' => CapabilityType.imageOcr,
      'audio' => CapabilityType.audioTranscribe,
      'video' => CapabilityType.videoTranscribe,
      'pdf' => CapabilityType.pdfToMarkdown,
      'document' => CapabilityType.wordToMarkdown,
      'spreadsheet' => CapabilityType.excelToMarkdown,
      _ => CapabilityType.linkClip,
    };
    final result = await _callCapability(
      CapabilityInput(
        type: type,
        value: attachmentUrl,
        file: file,
        variables: workflowFileVariables(
          file: file,
          attachmentUrl: attachmentUrl,
          inputKind: inputKind,
        ),
      ),
    );
    final mapped = result.data;
    if (mapped == null) return null;
    final content = mapped['content']?.toString().trim() ?? '';
    if (content.isEmpty) return null;
    final title = mapped['title']?.toString().trim().isNotEmpty == true
        ? mapped['title']!.toString().trim()
        : p.basename(file.path);
    return ImportedDocumentContent(
      markdownSection: '## $title\n\n$content',
      tags: ['API 转换', workflowInputKindLabel(inputKind)],
    );
  }

  Future<void> _saveCurrentEditor() async {
    final selected = _selected;
    if (selected == null) {
      _showSnack(editorNoNoteSelectedNotice('保存'));
      return;
    }
    await File(selected.path).writeAsString(_editor.text);
    await _loadNotes(preferredPath: selected.path);
    setState(() => _status = '笔记已更新');
  }

  Future<void> _organizeCurrentEditorWithAi() async {
    final selected = _selected;
    if (selected == null) return;
    if (!await _ensureAiProviderConfigured('AI 整理')) return;
    final source = markdownPreviewBody(_editor.text).trim();
    if (source.isEmpty) {
      _showSnack('当前笔记没有可整理内容');
      return;
    }
    setState(() {
      _busy = true;
      _status = '正在整理当前笔记';
    });
    try {
      final ai = await _enhanceWithAi(source, forceRemote: true);
      if (!mounted) return;
      final confirmed = await _confirmAiEnhancement(
        initial: ai,
        fallbackTitle: markdownTitleForShare(_editor.text, selected.title),
        fallbackTags: _autoTags('', source),
        markdown: _editor.text,
      );
      if (confirmed == null) {
        setState(() => _status = 'AI 整理已取消');
        return;
      }
      final updated = updateMarkdownAiMetadata(
        markdown: _editor.text,
        title: confirmed.title,
        summary: confirmed.summary,
        category: confirmed.category,
        tags: confirmed.tags.isEmpty ? _autoTags('', source) : confirmed.tags,
      );
      await File(selected.path).writeAsString(updated);
      await _loadNotes(preferredPath: selected.path);
      setState(() {
        _editor.text = updated;
        _preview = true;
        _status = 'AI 整理已写入 Markdown';
      });
      _showSnack('AI 摘要与标签已写入 Markdown');
    } catch (error) {
      setState(() => _status = 'AI 整理失败');
      _showSnack('AI 整理失败：$error');
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _ocrCurrentNoteImages({String? imageUrl}) async {
    final selected = _selected;
    if (selected == null) {
      _showSnack(editorNoNoteSelectedNotice('图片 OCR'));
      return;
    }
    final images = imageUrl == null
        ? imageAttachmentsFromMarkdown(_editor.text)
        : [imageUrl];
    if (images.isEmpty) {
      _showSnack('当前笔记没有可识别的图片附件');
      return;
    }
    if (!await _ensureWorkflowConfigured(inputKind: 'image', action: '图片 OCR')) {
      return;
    }
    await _runProcessingTask(
      label: imageUrl == null ? '识别本篇全部图片' : '识别图片文字',
      kind: 'image_ocr',
      payload: selected.path,
      action: () =>
          _performImageOcrForNote(notePath: selected.path, images: images),
    );
  }

  Future<void> _performImageOcrForNote({
    required String notePath,
    required List<String> images,
  }) async {
    final file = File(notePath);
    if (!file.existsSync()) {
      _showSnack('笔记文件不存在，无法写入 OCR 结果');
      return;
    }
    final results = <ImageOcrResult>[];
    for (final image in images) {
      final result = await _callCapability(
        CapabilityInput(
          type: CapabilityType.imageOcr,
          value: image,
          variables: workflowAttachmentVariables(
            attachmentUrl: image,
            inputKind: 'image',
          ),
        ),
      );
      final mapped = result.data;
      final content = mapped?['content']?.toString().trim() ?? '';
      if (content.isEmpty) continue;
      results.add(
        ImageOcrResult(
          imageUrl: image,
          text: content,
          title: mapped?['title']?.toString().trim() ?? '',
        ),
      );
    }
    if (results.isEmpty) {
      _showSnack('图片 OCR 没有返回文字，请检查设置里的 AI Provider');
      return;
    }
    final currentMarkdown = _selected?.path == notePath
        ? _editor.text
        : await file.readAsString();
    final updated = appendImageOcrResults(
      markdown: currentMarkdown,
      results: results,
    );
    await file.writeAsString(updated);
    await _loadNotes(preferredPath: notePath);
    if (!mounted) return;
    setState(() {
      _editor.text = updated;
      _status = '图片 OCR 已写入 Markdown';
    });
    _showSnack('已写入 ${results.length} 张图片的 OCR 结果');
  }

  Future<void> _autoProcessCapturedMedia({
    required File? file,
    required List<String> attachments,
  }) async {
    if (file == null || attachments.isEmpty) return;
    final imageCandidates = attachments
        .where((item) => attachmentKind(item) == 'image')
        .toList();
    final audioCandidates = attachments
        .where((item) => attachmentKind(item) == 'audio')
        .toList();
    final videoCandidates = attachments
        .where((item) => attachmentKind(item) == 'video')
        .toList();
    if (imageCandidates.isEmpty &&
        audioCandidates.isEmpty &&
        videoCandidates.isEmpty) {
      return;
    }
    if (_capturedMediaTextPolicy == CapturedMediaTextPolicy.linksOnly) {
      _showSnack('剪藏媒体已仅保存附件链接');
      return;
    }
    var images = _autoOcrImages ? imageCandidates : const <String>[];
    var audio = _autoTranscribeAudio ? audioCandidates : const <String>[];
    var videos = _autoTranscribeVideo ? videoCandidates : const <String>[];
    if (_capturedMediaTextPolicy == CapturedMediaTextPolicy.ask) {
      final selection = await _confirmCapturedMediaTextProcessing(
        imageCount: imageCandidates.length,
        audioCount: audioCandidates.length,
        videoCount: videoCandidates.length,
        defaultImages: images.isNotEmpty,
        defaultAudio: audio.isNotEmpty,
        defaultVideos: videos.isNotEmpty,
      );
      if (selection == null || !selection.anySelected) {
        _showSnack('已跳过本次媒体转文字，附件已保留');
        return;
      }
      images = selection.images ? imageCandidates : const <String>[];
      audio = selection.audio ? audioCandidates : const <String>[];
      videos = selection.videos ? videoCandidates : const <String>[];
    }
    if (images.isNotEmpty &&
        !await _ensureWorkflowConfigured(
          inputKind: 'image',
          action: '图片 OCR',
        )) {
      images = const <String>[];
    }
    if (audio.isNotEmpty &&
        !await _ensureWorkflowConfigured(inputKind: 'audio', action: '音频转文字')) {
      audio = const <String>[];
    }
    if (videos.isNotEmpty &&
        !await _ensureWorkflowConfigured(inputKind: 'video', action: '视频转文字')) {
      videos = const <String>[];
    }
    if (images.isEmpty && audio.isEmpty && videos.isEmpty) return;
    unawaited(
      _runProcessingTask(
        label: mediaAutoProcessTaskLabel(
          imageCount: images.length,
          audioCount: audio.length,
          videoCount: videos.length,
        ),
        kind: 'media_text',
        payload: file.path,
        action: () => _performMediaTextForNote(
          notePath: file.path,
          images: images,
          audio: audio,
          videos: videos,
        ),
      ),
    );
  }

  Future<_CapturedMediaTextSelection?> _confirmCapturedMediaTextProcessing({
    required int imageCount,
    required int audioCount,
    required int videoCount,
    required bool defaultImages,
    required bool defaultAudio,
    required bool defaultVideos,
  }) async {
    if (!mounted) return null;
    return showDialog<_CapturedMediaTextSelection>(
      context: context,
      builder: (dialogContext) {
        var processImages = defaultImages;
        var processAudio = defaultAudio;
        var processVideos = defaultVideos;
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('处理剪藏中的媒体？'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('mdAll 已保存原始附件。你可以选择本次是否继续把媒体转成文字并写回同一篇 Markdown。'),
                if (imageCount > 0)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: processImages,
                    onChanged: (value) =>
                        setDialogState(() => processImages = value ?? false),
                    secondary: const Icon(Symbols.image_search),
                    title: Text('$imageCount 张图片 OCR'),
                  ),
                if (audioCount > 0)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: processAudio,
                    onChanged: (value) =>
                        setDialogState(() => processAudio = value ?? false),
                    secondary: const Icon(Symbols.graphic_eq),
                    title: Text('$audioCount 段音频转写'),
                  ),
                if (videoCount > 0)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: processVideos,
                    onChanged: (value) =>
                        setDialogState(() => processVideos = value ?? false),
                    secondary: const Icon(Symbols.movie),
                    title: Text('$videoCount 个视频转写'),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(
                  dialogContext,
                ).pop(const _CapturedMediaTextSelection.none()),
                child: const Text('只保存附件'),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.of(dialogContext).pop(
                  _CapturedMediaTextSelection(
                    images: processImages,
                    audio: processAudio,
                    videos: processVideos,
                  ),
                ),
                icon: const Icon(Symbols.image_search),
                label: const Text('开始转文字'),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<bool> _confirmTextCapturePreflight(String input) async {
    final preview = input.replaceAll(RegExp(r'\s+'), ' ').trim();
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (context) {
        return AlertDialog(
          title: Text(capturePreflightTitleForText(input)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(capturePreflightActionForText(input)),
              const SizedBox(height: 10),
              Text(
                preview.characters.take(180).toString(),
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFF667067)),
              ),
              const SizedBox(height: 10),
              const Text(
                '取消或关闭窗口不会写入 Markdown、不会上传 S3、也不会调用 API。',
                style: TextStyle(color: Color(0xFF8A8A8A), fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('开始'),
            ),
          ],
        );
      },
    );
    return result == true;
  }

  Future<CapturePreflightChoice> _confirmFileCapturePreflight(
    List<String> paths,
  ) async {
    if (paths.isEmpty) return CapturePreflightChoice.cancel;
    final canExtract = capturePreflightFilesCanExtractText(paths);
    final result = await showDialog<CapturePreflightChoice>(
      context: context,
      barrierDismissible: true,
      builder: (context) {
        return AlertDialog(
          title: Text('检测到${capturePreflightFileSummary(paths)}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                canExtract
                    ? '是否在保存附件的同时尝试转成 Markdown 文字？'
                    : '是否保存这些附件并生成 Markdown 笔记？',
              ),
              const SizedBox(height: 10),
              const Text(
                '取消或关闭窗口不会写入 Markdown、不会上传 S3、也不会调用 API。',
                style: TextStyle(color: Color(0xFF8A8A8A), fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () =>
                  Navigator.of(context).pop(CapturePreflightChoice.cancel),
              child: const Text('取消'),
            ),
            OutlinedButton(
              onPressed: () =>
                  Navigator.of(context).pop(CapturePreflightChoice.saveOnly),
              child: const Text('只保存附件'),
            ),
            if (canExtract)
              FilledButton(
                onPressed: () =>
                    Navigator.of(context).pop(CapturePreflightChoice.process),
                child: const Text('转文字并保存'),
              )
            else
              FilledButton(
                onPressed: () =>
                    Navigator.of(context).pop(CapturePreflightChoice.process),
                child: const Text('保存'),
              ),
          ],
        );
      },
    );
    return result ?? CapturePreflightChoice.cancel;
  }

  Future<void> _performMediaTextForNote({
    required String notePath,
    required List<String> images,
    required List<String> audio,
    required List<String> videos,
  }) async {
    final file = File(notePath);
    if (!file.existsSync()) {
      _showSnack('笔记文件不存在，无法写入媒体转文字结果');
      return;
    }
    final imageResults = <ImageOcrResult>[];
    for (final image in images) {
      final result = await _callCapability(
        CapabilityInput(
          type: CapabilityType.imageOcr,
          value: image,
          variables: workflowAttachmentVariables(
            attachmentUrl: image,
            inputKind: 'image',
          ),
        ),
      );
      final mapped = result.data;
      final content = mapped?['content']?.toString().trim() ?? '';
      if (content.isEmpty) continue;
      imageResults.add(
        ImageOcrResult(
          imageUrl: image,
          text: content,
          title: mapped?['title']?.toString().trim() ?? '',
        ),
      );
    }

    final transcriptionResults = <MediaTranscriptionResult>[];
    for (final entry in [
      for (final item in audio) MapEntry('audio', item),
      for (final item in videos) MapEntry('video', item),
    ]) {
      final result = await _callCapability(
        CapabilityInput(
          type: entry.key == 'audio'
              ? CapabilityType.audioTranscribe
              : CapabilityType.videoTranscribe,
          value: entry.value,
          variables: workflowAttachmentVariables(
            attachmentUrl: entry.value,
            inputKind: entry.key,
          ),
        ),
      );
      final mapped = result.data;
      final content = mapped?['content']?.toString().trim() ?? '';
      if (content.isEmpty) continue;
      transcriptionResults.add(
        MediaTranscriptionResult(
          mediaUrl: entry.value,
          text: content,
          inputKind: entry.key,
          title: mapped?['title']?.toString().trim() ?? '',
        ),
      );
    }

    if (imageResults.isEmpty && transcriptionResults.isEmpty) {
      _showSnack('媒体转文字没有返回内容，请检查设置里的服务能力');
      return;
    }
    final currentMarkdown = _selected?.path == notePath
        ? _editor.text
        : await file.readAsString();
    var updated = appendImageOcrResults(
      markdown: currentMarkdown,
      results: imageResults,
    );
    updated = appendMediaTranscriptionResults(
      markdown: updated,
      results: transcriptionResults,
    );
    await file.writeAsString(updated);
    await _loadNotes(preferredPath: notePath);
    if (!mounted) return;
    setState(() {
      _editor.text = updated;
      _status = '媒体转文字已写入 Markdown';
    });
    _showSnack(
      '已写入 ${imageResults.length + transcriptionResults.length} 个媒体转文字结果',
    );
  }

  Future<void> _confirmPendingAiReview() async {
    final pending = _pendingAiReview;
    final selected = _selected;
    if (pending == null || selected == null) return;
    if (pending.notePath != selected.path) return;
    final confirmed = await _confirmAiEnhancement(
      initial: pending.enhancement,
      fallbackTitle: pending.fallbackTitle,
      fallbackTags: pending.fallbackTags,
      markdown: _editor.text,
    );
    if (confirmed == null) return;
    final source = markdownPreviewBody(_editor.text).trim();
    final updated = updateMarkdownAiMetadata(
      markdown: _editor.text,
      title: confirmed.title,
      summary: confirmed.summary,
      category: confirmed.category,
      tags: confirmed.tags.isEmpty
          ? (pending.fallbackTags.isEmpty
                ? _autoTags('', source)
                : pending.fallbackTags)
          : confirmed.tags,
    );
    await File(selected.path).writeAsString(updated);
    await _loadNotes(preferredPath: selected.path);
    setState(() {
      _editor.text = updated;
      _pendingAiReview = null;
      _preview = true;
      _status = 'AI 整理已确认';
    });
    _showSnack('AI 摘要与标签已写入 Markdown');
  }

  Future<void> _cancelPendingAiWrite() async {
    final pending = _pendingAiReview;
    if (pending == null) return;
    final file = File(pending.notePath);
    if (file.existsSync()) {
      await file.delete();
    }
    await _loadNotes();
    if (!mounted) return;
    setState(() {
      _pendingAiReview = null;
      _section = MdSection.inbox;
      _status = '已取消本次写入';
    });
    _showSnack('已取消本次写入，未保留 Markdown 笔记');
  }

  void _dismissPendingAiReview() {
    setState(() {
      _pendingAiReview = null;
      _status = '已跳过 AI 整理';
    });
  }

  Future<AiEnhancement?> _confirmAiEnhancement({
    required AiEnhancement initial,
    required String fallbackTitle,
    required List<String> fallbackTags,
    required String markdown,
  }) async {
    final titleController = TextEditingController(
      text: preferredAiTitle(initial.title, fallbackTitle),
    );
    final categoryController = TextEditingController(text: initial.category);
    final summaryController = TextEditingController(text: initial.summary);
    final tagsController = TextEditingController(
      text: (initial.tags.isEmpty ? fallbackTags : initial.tags).join(', '),
    );
    try {
      return await showDialog<AiEnhancement>(
        context: context,
        builder: (context) => Dialog.fullscreen(
          backgroundColor: _paper,
          child: SafeArea(
            child: Column(
              children: [
                Container(
                  height: 48,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: _line)),
                  ),
                  child: Row(
                    children: [
                      const _AppMark(size: 24),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          '收件箱 · 确认并保存',
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('取消'),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: _sage),
                        onPressed: () {
                          final tags = splitAiTags(tagsController.text);
                          Navigator.of(context).pop(
                            AiEnhancement(
                              title: titleController.text.trim(),
                              summary: summaryController.text.trim(),
                              category: categoryController.text.trim(),
                              tags: tags,
                              source: initial.source,
                              diagnostic: initial.diagnostic,
                            ),
                          );
                        },
                        icon: const Icon(Symbols.done),
                        label: const Text('确认并写入'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wide = constraints.maxWidth >= 860;
                      final form = _AiConfirmMetadataPanel(
                        titleController: titleController,
                        categoryController: categoryController,
                        tagsController: tagsController,
                        summaryController: summaryController,
                      );
                      final preview = _AiConfirmPreviewPanel(
                        title: titleController.text,
                        markdown: markdown,
                      );
                      if (!wide) {
                        return ListView(
                          children: [
                            form,
                            const Divider(height: 1),
                            SizedBox(height: 680, child: preview),
                          ],
                        );
                      }
                      return Row(
                        children: [
                          SizedBox(width: 320, child: form),
                          const VerticalDivider(width: 1),
                          Expanded(child: preview),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } finally {
      titleController.dispose();
      categoryController.dispose();
      summaryController.dispose();
      tagsController.dispose();
    }
  }

  Future<String> _uploadAttachmentIfConfigured(
    File file, {
    String objectFolder = 'mdall',
    bool showFailureSnack = true,
  }) async {
    final endpoint = _s3EndpointController.text.trim();
    final bucket = _s3BucketController.text.trim();
    final accessKey = _s3AccessKeyController.text.trim();
    final secretKey = _s3SecretKeyController.text.trim();
    final localLink = vaultRelativeAttachmentLink(
      rootPath: _vault?.path,
      filePath: file.path,
    );
    if (endpoint.isEmpty ||
        bucket.isEmpty ||
        accessKey.isEmpty ||
        secretKey.isEmpty) {
      return localLink;
    }

    final normalizedEndpoint = endpoint
        .replaceFirst(RegExp(r'^https?://'), '')
        .replaceFirst(RegExp(r'/$'), '');
    final objectName = s3ObjectName(
      folder: objectFolder,
      fileName: p.basename(file.path),
      id: _uuid.v4(),
      now: DateTime.now(),
    );
    try {
      final minio = Minio(
        endPoint: normalizedEndpoint,
        accessKey: accessKey,
        secretKey: secretKey,
        region: _s3RegionController.text.trim().isEmpty
            ? null
            : _s3RegionController.text.trim(),
        useSSL:
            endpoint.startsWith('https://') || !endpoint.startsWith('http://'),
      );
      await minio.fPutObject(bucket, objectName, file.path);
      final publicBase = _s3PublicBaseController.text.trim();
      if (publicBase.isNotEmpty) {
        return '${publicBase.replaceFirst(RegExp(r'/$'), '')}/$objectName';
      }
      return '${endpoint.replaceFirst(RegExp(r'/$'), '')}/$bucket/$objectName';
    } catch (error) {
      if (showFailureSnack) {
        _showSnack('S3 上传失败，已保留本地附件：${p.basename(file.path)}');
      }
      return localLink;
    }
  }

  Future<List<String>> _mirrorRemoteAttachments(List<String> urls) async {
    final root = _vault;
    if (root == null || urls.isEmpty) return urls;
    final mirrored = <String>[];
    for (final url in urls.take(24)) {
      final dataAttachment = decodeDataUriAttachment(url);
      if (dataAttachment != null) {
        try {
          final target = uniqueFileCandidate(
            File(
              p.join(
                root.path,
                'Attachments',
                dataUriAttachmentFileName(dataAttachment.contentType),
              ),
            ),
          );
          await target.parent.create(recursive: true);
          await target.writeAsBytes(dataAttachment.bytes, flush: true);
          mirrored.add(await _uploadAttachmentIfConfigured(target));
        } catch (_) {
          mirrored.add(url);
        }
        continue;
      }
      final uri = Uri.tryParse(url);
      if (uri == null ||
          !uri.hasAbsolutePath ||
          !uri.scheme.startsWith('http')) {
        mirrored.add(url);
        continue;
      }
      try {
        final response = await http
            .get(uri, headers: const {'User-Agent': 'mdAll/1.0'})
            .timeout(const Duration(seconds: 18));
        if (response.statusCode < 200 || response.statusCode >= 300) {
          mirrored.add(url);
          continue;
        }
        final target = uniqueFileCandidate(
          File(
            p.join(
              root.path,
              'Attachments',
              remoteAttachmentFileName(uri, response.headers['content-type']),
            ),
          ),
        );
        await target.parent.create(recursive: true);
        await target.writeAsBytes(response.bodyBytes, flush: true);
        mirrored.add(await _uploadAttachmentIfConfigured(target));
      } catch (_) {
        mirrored.add(url);
      }
    }
    if (urls.length > mirrored.length) {
      mirrored.addAll(urls.skip(mirrored.length));
    }
    return mirrored;
  }

  Future<void> _shareCurrent() async {
    final selected = _selected;
    if (selected == null) {
      _showSnack(editorNoNoteSelectedNotice('分享'));
      return;
    }
    final markdown = _editor.text.isEmpty ? selected.markdown : _editor.text;
    final shareTitle = markdownTitleForShare(markdown, selected.title);
    final shareFile = await writeMarkdownShareFile(
      directory: await getTemporaryDirectory(),
      title: shareTitle,
      markdown: markdown,
    );
    await Share.shareXFiles(
      [XFile(shareFile.path, mimeType: 'text/markdown')],
      subject: shareTitle,
      text: '由 mdAll 分享的 Markdown 文件',
    );
  }

  Future<void> _handleInboxNoteAction(
    CaptureItem item,
    InboxNoteAction action,
  ) async {
    switch (action) {
      case InboxNoteAction.multiSelect:
        setState(() {
          _inboxMultiSelectMode = true;
          _selectedInboxPaths.add(item.path);
          _inboxSelectionAnchor = item.path;
          _selected = item;
          _editor.text = item.markdown;
        });
        return;
      case InboxNoteAction.copyMarkdown:
        await Clipboard.setData(ClipboardData(text: _markdownForItem(item)));
        _showSnack('Markdown 已复制');
        return;
      case InboxNoteAction.copyPath:
        await Clipboard.setData(ClipboardData(text: item.path));
        _showSnack('笔记路径已复制');
        return;
      case InboxNoteAction.copySource:
        final source = _sourceLinkForItem(item);
        await Clipboard.setData(ClipboardData(text: source ?? item.path));
        _showSnack(source == null ? '没有来源链接，已复制文件路径' : '来源链接已复制');
        return;
      case InboxNoteAction.share:
        await _shareItem(item);
        return;
      case InboxNoteAction.archive:
        await _moveItemToVaultFolder(item, 'Archive', '已归档');
        return;
      case InboxNoteAction.delete:
        await _moveItemToVaultFolder(item, 'Trash', '已移到 Trash');
        return;
    }
  }

  Future<void> _handleInboxBulkAction(
    List<CaptureItem> items,
    InboxNoteAction action,
  ) async {
    final targets = items
        .where((item) => _selectedInboxPaths.contains(item.path))
        .toList();
    if (targets.isEmpty) {
      _showSnack('请先选择笔记');
      return;
    }
    switch (action) {
      case InboxNoteAction.multiSelect:
        return;
      case InboxNoteAction.copyMarkdown:
        await Clipboard.setData(
          ClipboardData(
            text: targets.map(_markdownForItem).join('\n\n---\n\n'),
          ),
        );
        _showSnack('已复制 ${targets.length} 篇 Markdown');
        return;
      case InboxNoteAction.copyPath:
        await Clipboard.setData(
          ClipboardData(text: targets.map((item) => item.path).join('\n')),
        );
        _showSnack('已复制 ${targets.length} 个文件路径');
        return;
      case InboxNoteAction.copySource:
        final links = targets
            .map(_sourceLinkForItem)
            .whereType<String>()
            .where((item) => item.trim().isNotEmpty)
            .join('\n');
        await Clipboard.setData(
          ClipboardData(
            text: links.isEmpty ? targets.map((e) => e.path).join('\n') : links,
          ),
        );
        _showSnack(links.isEmpty ? '没有来源链接，已复制文件路径' : '已复制来源链接');
        return;
      case InboxNoteAction.share:
        await _shareItems(targets);
        return;
      case InboxNoteAction.archive:
        await _moveItemsToVaultFolder(
          targets,
          'Archive',
          '已归档 ${targets.length} 篇',
        );
        return;
      case InboxNoteAction.delete:
        await _moveItemsToVaultFolder(
          targets,
          'Trash',
          '已移到 Trash：${targets.length} 篇',
        );
        return;
    }
  }

  String _markdownForItem(CaptureItem item) {
    if (_selected?.path == item.path && _editor.text.trim().isNotEmpty) {
      return _editor.text;
    }
    return item.markdown;
  }

  String? _sourceLinkForItem(CaptureItem item) {
    final source = _frontmatterValue(_markdownForItem(item), 'source_url');
    if (source == null || source.trim().isEmpty) return null;
    return source.trim();
  }

  Future<void> _shareItem(CaptureItem item) async {
    final markdown = _markdownForItem(item);
    final shareTitle = markdownTitleForShare(markdown, item.title);
    final shareFile = await writeMarkdownShareFile(
      directory: await getTemporaryDirectory(),
      title: shareTitle,
      markdown: markdown,
    );
    await Share.shareXFiles(
      [XFile(shareFile.path, mimeType: 'text/markdown')],
      subject: shareTitle,
      text: '由 mdAll 分享的 Markdown 文件',
    );
  }

  Future<void> _shareItems(List<CaptureItem> items) async {
    final directory = await getTemporaryDirectory();
    final files = <XFile>[];
    for (final item in items.take(20)) {
      final markdown = _markdownForItem(item);
      final shareTitle = markdownTitleForShare(markdown, item.title);
      final shareFile = await writeMarkdownShareFile(
        directory: directory,
        title: shareTitle,
        markdown: markdown,
      );
      files.add(XFile(shareFile.path, mimeType: 'text/markdown'));
    }
    await Share.shareXFiles(
      files,
      subject: items.length == 1 ? items.first.title : 'mdAll Markdown 批量分享',
      text: '由 mdAll 分享的 Markdown 文件',
    );
  }

  Future<void> _moveItemToVaultFolder(
    CaptureItem item,
    String folder,
    String doneMessage,
  ) async {
    final root = _vault;
    if (root == null) {
      _showSnack('Vault 尚未初始化');
      return;
    }
    final source = File(item.path);
    if (!source.existsSync()) {
      _showSnack('笔记文件不存在');
      await _loadNotes();
      if (mounted) setState(() {});
      return;
    }
    if (_selected?.path == item.path && _editor.text.trim().isNotEmpty) {
      await source.writeAsString(_editor.text);
    }
    final target = archiveOrTrashNoteTarget(
      root: root,
      source: source,
      folder: folder,
    );
    await target.parent.create(recursive: true);
    await source.rename(target.path);
    await _loadNotes();
    if (!mounted) return;
    if (_selected?.path == item.path) {
      _selected = selectedCaptureItem(_items, target.path);
      _editor.text = _selected?.markdown ?? '';
    }
    setState(() => _status = doneMessage);
    _showSnack(doneMessage);
  }

  Future<void> _moveItemsToVaultFolder(
    List<CaptureItem> items,
    String folder,
    String doneMessage,
  ) async {
    for (final item in items) {
      await _moveSingleItemToVaultFolder(item, folder);
    }
    await _loadNotes();
    if (!mounted) return;
    _selectedInboxPaths.clear();
    _inboxSelectionAnchor = null;
    _inboxMultiSelectMode = false;
    setState(() => _status = doneMessage);
    _showSnack(doneMessage);
  }

  Future<File?> _moveSingleItemToVaultFolder(
    CaptureItem item,
    String folder,
  ) async {
    final root = _vault;
    if (root == null) return null;
    final source = File(item.path);
    if (!source.existsSync()) return null;
    if (_selected?.path == item.path && _editor.text.trim().isNotEmpty) {
      await source.writeAsString(_editor.text);
    }
    final target = archiveOrTrashNoteTarget(
      root: root,
      source: source,
      folder: folder,
    );
    await target.parent.create(recursive: true);
    return source.rename(target.path);
  }

  Future<void> _openCurrentNoteLocation() async {
    final selected = _selected;
    if (selected == null) return;
    if (Platform.isMacOS) {
      final result = await Process.run('open', ['-R', selected.path]);
      if (result.exitCode == 0) {
        _showSnack('已在 Finder 定位笔记');
        return;
      }
    }
    await Clipboard.setData(ClipboardData(text: selected.path));
    _showSnack('笔记路径已复制');
  }

  Future<void> _exportVaultBackup() async {
    final root = _vault;
    if (root == null || !root.existsSync()) {
      _showSnack('Vault 尚未初始化');
      return;
    }
    setState(() {
      _busy = true;
      _status = '正在打包 Vault';
    });
    try {
      final file = await createLocalVaultBackupFile(root);
      setState(() {
        _backupStatus = latestVaultBackupSummary(root);
        _status = 'Vault 备份已生成';
      });
      await Share.shareXFiles([
        XFile(file.path, mimeType: 'application/zip'),
      ], subject: 'mdAll Vault Backup');
    } catch (error) {
      setState(() => _status = 'Vault 备份失败');
      _showSnack('Vault 备份失败：$error');
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _backupVaultToS3() async {
    final root = _vault;
    if (root == null || !root.existsSync()) {
      _showSnack('Vault 尚未初始化');
      return;
    }
    if (!await _ensureS3Configured('备份 Vault 到 S3')) return;
    setState(() {
      _busy = true;
      _status = '正在备份 Vault 到 S3';
    });
    try {
      final file = await createLocalVaultBackupFile(root);
      final uploaded = await _uploadAttachmentIfConfigured(
        file,
        objectFolder: 'mdall/backups',
      );
      if (!uploaded.startsWith(RegExp(r'https?://'))) {
        throw Exception('S3 未返回远程链接');
      }
      await Clipboard.setData(ClipboardData(text: uploaded));
      await _safeStorageWrite(key: 'last_remote_backup_url', value: uploaded);
      setState(() {
        _backupStatus = latestVaultBackupSummary(root);
        _lastRemoteBackupUrl = uploaded;
        _status = 'Vault 已备份到 S3，链接已复制';
      });
      _showSnack('Vault 已备份到 S3，链接已复制');
    } catch (error) {
      setState(() => _status = 'Vault 远程备份失败');
      _showSnack('Vault 远程备份失败：$error');
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _importVaultBackup() async {
    final root = _vault;
    if (root == null || !root.existsSync()) {
      _showSnack('Vault 尚未初始化');
      return;
    }
    final result = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'ZIP 备份', extensions: ['zip']),
      ],
    );
    if (result == null) return;
    setState(() {
      _busy = true;
      _status = '正在导入 Vault 备份';
    });
    try {
      final count = await restoreVaultBackupArchive(
        root,
        await File(result.path).readAsBytes(),
      );
      await _ensureVault();
      await _loadNotes();
      await _loadSavedWorkflows();
      await _loadWorkflowCreatorSessions();
      await _loadWorkflowDiagnostics();
      setState(() {
        _backupStatus = latestVaultBackupSummary(root);
        _status = 'Vault 备份已导入 $count 个文件';
        _section = MdSection.inbox;
      });
      _showSnack('Vault 备份已导入 $count 个文件');
    } catch (error) {
      setState(() => _status = 'Vault 备份导入失败');
      _showSnack('Vault 备份导入失败：$error');
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _showImportBackupUrlDialog() async {
    final controller = TextEditingController(
      text: preferredBackupImportUrl(_lastRemoteBackupUrl),
    );
    final url = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('从链接导入备份'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: '备份 ZIP 链接',
            hintText: 'https://example.com/mdAll-vault.zip',
            prefixIcon: Icon(Symbols.link),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (url == null || url.trim().isEmpty) return;
    await _importVaultBackupFromUrl(url.trim());
  }

  Future<void> _importVaultBackupFromUrl(String url) async {
    final root = _vault;
    if (root == null || !root.existsSync()) {
      _showSnack('Vault 尚未初始化');
      return;
    }
    final uri = Uri.tryParse(url);
    if (!isHttpBackupUrl(url) || uri == null) {
      _showSnack('请输入 http 或 https 备份链接');
      return;
    }
    setState(() {
      _busy = true;
      _status = '正在下载 Vault 备份';
    });
    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 45));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception('HTTP ${response.statusCode}');
      }
      final count = await restoreVaultBackupArchive(root, response.bodyBytes);
      await _ensureVault();
      await _loadNotes();
      await _loadSavedWorkflows();
      await _loadWorkflowCreatorSessions();
      await _loadWorkflowDiagnostics();
      setState(() {
        _backupStatus = latestVaultBackupSummary(root);
        _status = '远程备份已导入 $count 个文件';
        _section = MdSection.inbox;
      });
      _showSnack('远程备份已导入 $count 个文件');
    } catch (error) {
      setState(() => _status = '远程备份导入失败');
      _showSnack('远程备份导入失败：$error');
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _copyCurrent() async {
    final text = _editor.text.isEmpty ? _selected?.markdown : _editor.text;
    if (text == null || text.isEmpty) {
      _showSnack(editorNoNoteSelectedNotice('复制'));
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    _showSnack('Markdown 已复制');
  }

  Future<bool> _saveSettings({
    bool showMessage = true,
    bool auto = false,
  }) async {
    if (_savingSettings && auto) return _secureStorageAvailable;
    _settingsSaveDebounce?.cancel();
    _settingsAutoSavePending = false;
    final apiId = _apiIdController.text.trim();
    final apiKey = _apiKeyController.text.trim();
    final s3Endpoint = _s3EndpointController.text.trim();
    final s3Bucket = _s3BucketController.text.trim();
    final s3AccessKey = _s3AccessKeyController.text.trim();
    final s3SecretKey = _s3SecretKeyController.text.trim();
    final s3Region = _s3RegionController.text.trim();
    final s3PublicBase = _s3PublicBaseController.text.trim();
    final aiBaseUrl = _aiBaseUrlController.text.trim();
    final aiModel = _aiModelController.text.trim();
    final aiKey = _aiKeyController.text.trim();
    final rawNotePathPattern = _notePathPatternController.text;
    _savingSettings = true;
    if (mounted) {
      setState(() {
        _settingsSaveStatus = '正在自动保存...';
        if (showMessage) _status = '正在保存设置';
      });
    }
    if (showMessage) {
      _showSnack('正在保存设置');
    }
    var ok = true;
    try {
      ok &= await _safeStorageWrite(key: 'apihz_id', value: apiId);
      ok &= await _safeStorageWrite(key: 'apihz_key', value: apiKey);
      ok &= await _safeStorageWrite(key: 's3_endpoint', value: s3Endpoint);
      ok &= await _safeStorageWrite(key: 's3_bucket', value: s3Bucket);
      ok &= await _safeStorageWrite(key: 's3_access_key', value: s3AccessKey);
      ok &= await _safeStorageWrite(key: 's3_secret_key', value: s3SecretKey);
      ok &= await _safeStorageWrite(key: 's3_region', value: s3Region);
      ok &= await _safeStorageWrite(key: 's3_public_base', value: s3PublicBase);
      ok &= await _safeStorageWrite(key: 'ai_base_url', value: aiBaseUrl);
      ok &= await _safeStorageWrite(key: 'ai_model', value: aiModel);
      ok &= await _safeStorageWrite(key: 'ai_key', value: aiKey);
      final normalizedPattern = normalizedNotePathPattern(rawNotePathPattern);
      ok &= await _safeStorageWrite(
        key: 'note_path_pattern',
        value: normalizedPattern,
      );
      if (_notePathPatternController.text != normalizedPattern) {
        _notePathPatternController.text = normalizedPattern;
      }
      ok &= await _safeStorageWrite(
        key: 'auto_extract_imported_text',
        value: _autoExtractImportedText.toString(),
      );
      ok &= await _safeStorageWrite(
        key: 'auto_ocr_images',
        value: _autoOcrImages.toString(),
      );
      ok &= await _safeStorageWrite(
        key: 'auto_transcribe_audio',
        value: _autoTranscribeAudio.toString(),
      );
      ok &= await _safeStorageWrite(
        key: 'auto_transcribe_video',
        value: _autoTranscribeVideo.toString(),
      );
      ok &= await _safeStorageWrite(
        key: 'captured_media_text_policy',
        value: _capturedMediaTextPolicy.name,
      );
      ok &= await _safeStorageWrite(
        key: 'auto_parse_documents',
        value: _autoParseDocuments.toString(),
      );
      ok &= await _safeStorageWrite(
        key: 'auto_enhance_with_ai',
        value: _autoEnhanceWithAi.toString(),
      );
      if (ok) {
        _secureStorageAvailable = true;
        _lastSecureStorageError = null;
      }
      if (mounted) {
        setState(
          () => _settingsSaveStatus = ok ? '已自动保存' : '本地配置存储不可用，配置未持久保存',
        );
      }
      if (showMessage) {
        _showSnack(ok ? '设置已保存' : '本地配置存储不可用，配置未持久保存');
      }
      return ok;
    } catch (error) {
      _recordSecureStorageError(error);
      if (mounted) {
        setState(() => _settingsSaveStatus = '本地配置存储不可用，配置未持久保存');
      }
      if (showMessage) {
        _showSnack('本地配置存储不可用，配置未持久保存：${_secureStorageErrorSummary()}');
      }
      return false;
    } finally {
      _savingSettings = false;
    }
  }

  Future<void> _setAutoExtractImportedText(bool value) async {
    setState(() => _autoExtractImportedText = value);
    await _safeStorageWrite(
      key: 'auto_extract_imported_text',
      value: value.toString(),
    );
    _showSnack(value ? '导入时会自动抽取正文' : '导入时仅保留附件链接');
  }

  Future<void> _setAutoOcrImages(bool value) async {
    setState(() => _autoOcrImages = value);
    await _safeStorageWrite(key: 'auto_ocr_images', value: value.toString());
    _showSnack(value ? '图片会自动进入 OCR 流程' : '图片只保存附件链接');
  }

  Future<void> _setAutoTranscribeAudio(bool value) async {
    setState(() => _autoTranscribeAudio = value);
    await _safeStorageWrite(
      key: 'auto_transcribe_audio',
      value: value.toString(),
    );
    _showSnack(value ? '音频会自动进入转写流程' : '音频只保存附件链接');
  }

  Future<void> _setAutoTranscribeVideo(bool value) async {
    setState(() => _autoTranscribeVideo = value);
    await _safeStorageWrite(
      key: 'auto_transcribe_video',
      value: value.toString(),
    );
    _showSnack(value ? '视频会自动进入转写流程' : '视频只保存附件链接');
  }

  Future<void> _setCapturedMediaTextPolicy(
    CapturedMediaTextPolicy value,
  ) async {
    setState(() => _capturedMediaTextPolicy = value);
    await _safeStorageWrite(
      key: 'captured_media_text_policy',
      value: value.name,
    );
    _showSnack('剪藏媒体处理：${capturedMediaTextPolicyLabel(value)}');
  }

  Future<void> _setAutoParseDocuments(bool value) async {
    setState(() => _autoParseDocuments = value);
    await _safeStorageWrite(
      key: 'auto_parse_documents',
      value: value.toString(),
    );
    _showSnack(value ? '文档、PDF 和表格会自动解析' : '文档、PDF 和表格只保存附件链接');
  }

  Future<void> _setAutoEnhanceWithAi(bool value) async {
    setState(() => _autoEnhanceWithAi = value);
    await _safeStorageWrite(
      key: 'auto_enhance_with_ai',
      value: value.toString(),
    );
    _showSnack(value ? '生成后会自动摘要、打标签和优化标题' : '已关闭自动 AI 整理，可在编辑器手动触发');
  }

  Future<void> _chooseVaultDirectory() async {
    final selectedPath = await getDirectoryPath(
      initialDirectory: _vault?.path,
      confirmButtonText: '使用此文件夹',
      canCreateDirectories: true,
    );
    if (selectedPath == null || selectedPath.trim().isEmpty) return;
    final directory = Directory(selectedPath.trim());
    setState(() {
      _busy = true;
      _status = '正在切换 Vault';
    });
    try {
      await directory.create(recursive: true);
      await _safeStorageWrite(key: 'vault_path', value: directory.path);
      _vault = directory;
      await _ensureVault();
      await _loadNotes();
      await _loadSavedWorkflows();
      await _loadWorkflowCreatorSessions();
      await _loadWorkflowDiagnostics();
      _backupStatus = latestVaultBackupSummary(directory);
      if (_items.isEmpty) {
        await _createWelcomeNote();
      }
      setState(() {
        _section = MdSection.settings;
        _status = '已切换 Vault';
      });
      _showSnack('Vault 已切换');
    } catch (error) {
      setState(() => _status = 'Vault 切换失败');
      _showSnack('Vault 切换失败：$error');
    } finally {
      setState(() => _busy = false);
    }
  }

  Future<void> _copyVaultPath() async {
    final path = _vault?.path;
    if (path == null || path.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: path));
    _showSnack('Vault 路径已复制');
  }

  Future<void> _openVaultLocation() async {
    final root = _vault;
    if (root == null) return;
    if (Platform.isMacOS) {
      final result = await Process.run('open', [root.path]);
      if (result.exitCode == 0) {
        _showSnack('已在 Finder 打开 Vault');
      } else {
        await _copyVaultPath();
      }
      return;
    }
    await _copyVaultPath();
  }

  Future<void> _openLatestBackupLocation() async {
    final root = _vault;
    if (root == null) return;
    final backup = latestVaultBackupFile(root);
    if (backup == null) {
      _showSnack('还没有本地备份');
      return;
    }
    if (Platform.isMacOS) {
      final result = await Process.run('open', ['-R', backup.path]);
      if (result.exitCode == 0) {
        _showSnack('已在 Finder 定位备份');
        return;
      }
    }
    await Clipboard.setData(ClipboardData(text: backup.path));
    _showSnack('备份路径已复制');
  }

  void _select(CaptureItem item) {
    final intent = inboxSelectionIntentFromPressedKeys(
      HardwareKeyboard.instance.logicalKeysPressed,
    );
    final openEditor = shouldOpenEditorOnInboxSelect(
      MediaQuery.sizeOf(context).width,
    );
    setState(() {
      if (_inboxMultiSelectMode || intent != InboxSelectionIntent.replace) {
        final selectedPaths = updateInboxSelection(
          items: _items,
          currentPaths: _selectedInboxPaths,
          clicked: item,
          anchorPath: _inboxSelectionAnchor,
          intent: intent == InboxSelectionIntent.replace
              ? InboxSelectionIntent.toggle
              : intent,
        );
        _selectedInboxPaths
          ..clear()
          ..addAll(selectedPaths);
        _inboxSelectionAnchor = item.path;
        _inboxMultiSelectMode = true;
      } else {
        _selectedInboxPaths.clear();
        _inboxSelectionAnchor = null;
      }
      _selected = item;
      _editor.text = item.markdown;
      _section = openEditor ? MdSection.editor : MdSection.inbox;
    });
  }

  void _clearInboxSelection() {
    setState(() {
      _selectedInboxPaths.clear();
      _inboxSelectionAnchor = null;
      _inboxMultiSelectMode = false;
    });
  }

  void _handleDrawerPointerDown(PointerDownEvent event) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= sideMenuInlineBreakpoint ||
        _scaffoldKey.currentState?.isDrawerOpen == true) {
      _drawerDragStart = null;
      _drawerDragOpened = false;
      return;
    }
    _drawerDragStart = event.position.dx <= drawerSwipeStartMaxX
        ? event.position
        : null;
    _drawerDragOpened = false;
  }

  void _handleDrawerPointerMove(PointerMoveEvent event) {
    final start = _drawerDragStart;
    if (start == null || _drawerDragOpened) return;
    final width = MediaQuery.sizeOf(context).width;
    if (drawerSwipeShouldOpen(
      screenWidth: width,
      start: start,
      current: event.position,
      drawerOpen: _scaffoldKey.currentState?.isDrawerOpen == true,
    )) {
      _drawerDragOpened = true;
      _scaffoldKey.currentState?.openDrawer();
    }
  }

  void _resetDrawerPointer() {
    _drawerDragStart = null;
    _drawerDragOpened = false;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: _boot,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        return CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.keyN, meta: true):
                _createBlankNote,
            const SingleActivator(LogicalKeyboardKey.keyL, meta: true):
                _showInputSheet,
            const SingleActivator(LogicalKeyboardKey.keyS, meta: true):
                _saveFromShortcut,
            const SingleActivator(
              LogicalKeyboardKey.keyC,
              meta: true,
              shift: true,
            ): () =>
                unawaited(_copyCurrent()),
            const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
                _focusSearch,
            const SingleActivator(LogicalKeyboardKey.keyB, meta: true): () =>
                _formatEditorShortcut(
                  const MarkdownInsertCommand(
                    before: '**',
                    after: '**',
                    selectionStartOffset: 2,
                  ),
                ),
            const SingleActivator(LogicalKeyboardKey.keyI, meta: true): () =>
                _formatEditorShortcut(
                  const MarkdownInsertCommand(
                    before: '*',
                    after: '*',
                    selectionStartOffset: 1,
                  ),
                ),
            const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
                _formatEditorShortcut(
                  const MarkdownInsertCommand(
                    before: '[',
                    after: '](https://)',
                    placeholder: '文字',
                    selectionStartOffset: 1,
                    selectionEndOffset: 3,
                  ),
                ),
          },
          child: Focus(
            autofocus: true,
            child: PopScope(
              canPop: _section == MdSection.inbox,
              onPopInvokedWithResult: (didPop, result) {
                if (!didPop && _section != MdSection.inbox) {
                  _switchSection(MdSection.inbox);
                }
              },
              child: Scaffold(
                key: _scaffoldKey,
                drawer: _SideMenu(
                  section: _section,
                  filter: _inboxFilter,
                  items: _items,
                  onChange: _switchSection,
                  onFilterChange: _setInboxFilter,
                  onOpenSettingsSection: _openSettingsSection,
                ),
                body: NotificationListener<ScrollNotification>(
                  onNotification: _handleDockScrollNotification,
                  child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: _handleDrawerPointerDown,
                    onPointerMove: _handleDrawerPointerMove,
                    onPointerUp: (_) => _resetDrawerPointer(),
                    onPointerCancel: (_) => _resetDrawerPointer(),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final wide = shouldUseDesktopWorkspace(
                          constraints.maxWidth,
                        );
                        return Stack(
                          children: [
                            if (wide) _desktopShell() else _mobileShell(),
                            if (_section != MdSection.settings)
                              AdaptiveGlassCaptureDock(
                                wide: wide,
                                collapsed: wide ? _dockCollapsedByScroll : true,
                                isRecording: _isRecording,
                                onExpanded: () => setState(
                                  () => _dockCollapsedByScroll = false,
                                ),
                                onRecord: _toggleRecording,
                                onCamera: _capturePhoto,
                                onUpload: _pickFiles,
                                onInput: _showInputSheet,
                                onClipboard: _captureClipboard,
                                onClipWeb: _captureWebClip,
                                onSettings: () =>
                                    _switchSection(MdSection.settings),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _desktopShell() {
    final visibleItems = filterCaptureItems(
      _items,
      _searchController.text,
      filter: _inboxFilter,
    );
    final useInlineSideMenu = shouldUseInlineSideMenu(
      MediaQuery.sizeOf(context).width,
    );
    final useNoteEditorShell =
        _section == MdSection.inbox || _section == MdSection.editor;
    final mainContent = useNoteEditorShell
        ? _MacInboxEditorShell(
            items: visibleItems,
            totalCount: _items.length,
            filter: _inboxFilter,
            selected: _selected,
            searchController: _searchController,
            searchFocusNode: _searchFocusNode,
            onSearchChanged: (_) => setState(() {}),
            onFilterChanged: _setInboxFilter,
            onSelect: _select,
            onSettings: () => _switchSection(MdSection.settings),
            initialListWidth: _macArticleListWidth,
            onListWidthChanged: _setMacArticleListWidth,
            onNewNote: _createBlankNote,
            selectedPaths: _selectedInboxPaths,
            onClearSelection: _clearInboxSelection,
            onBulkAction: _handleInboxBulkAction,
            onAction: _handleInboxNoteAction,
            editor: _EditorView(
              selected: _selected,
              controller: _editor,
              pendingAiReview:
                  _pendingAiReview != null &&
                      _selected != null &&
                      _pendingAiReview!.notePath == _selected!.path
                  ? _pendingAiReview
                  : null,
              preview: _preview,
              onPreviewChanged: (value) => setState(() => _preview = value),
              onSave: _saveCurrentEditor,
              onCopy: _copyCurrent,
              onShare: _shareCurrent,
              onOpenLocation: _openCurrentNoteLocation,
              onOrganizeAi: _organizeCurrentEditorWithAi,
              onOcrAllImages: () => _ocrCurrentNoteImages(),
              onOcrImage: (image) => _ocrCurrentNoteImages(imageUrl: image),
              onConfirmPendingAi: _confirmPendingAiReview,
              onCancelPendingWrite: _cancelPendingAiWrite,
              onDismissPendingAi: _dismissPendingAiReview,
              appFlowyEditorKey: _appFlowyEditorKey,
              onInsert: _insertMarkdown,
              embedded: true,
            ),
          )
        : Column(
            children: [
              _TopBar(
                status: _status,
                busy: _busy,
                searchController: _searchController,
                searchFocusNode: _searchFocusNode,
                onSearchChanged: (_) => setState(() {}),
                onMenu: () => _scaffoldKey.currentState?.openDrawer(),
                onSettings: () => _switchSection(MdSection.settings),
              ),
              Expanded(child: _contentFor(_section)),
            ],
          );

    return Row(
      children: [
        if (useInlineSideMenu)
          _SideMenu(
            section: _section,
            filter: _inboxFilter,
            items: _items,
            onChange: _switchSection,
            onFilterChange: _setInboxFilter,
            onOpenSettingsSection: _openSettingsSection,
          ),
        Expanded(child: mainContent),
      ],
    );
  }

  Widget _mobileShell() {
    return SafeArea(
      child: Column(
        children: [
          _TopBar(
            status: _status,
            busy: _busy,
            searchController: _searchController,
            searchFocusNode: _searchFocusNode,
            onSearchChanged: (_) => setState(() {}),
            onMenu: () => _scaffoldKey.currentState?.openDrawer(),
            onSettings: () => _switchSection(MdSection.settings),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: _contentFor(_section),
            ),
          ),
        ],
      ),
    );
  }

  Widget _contentFor(MdSection section) {
    switch (section) {
      case MdSection.inbox:
        final visibleItems = filterCaptureItems(
          _items,
          _searchController.text,
          filter: _inboxFilter,
        );
        return _InboxView(
          items: visibleItems,
          tasks: _tasks,
          diagnostics: _workflowDiagnostics,
          totalCount: _items.length,
          filter: _inboxFilter,
          selected: _selected,
          searchController: _searchController,
          searchFocusNode: _searchFocusNode,
          onSearchChanged: (_) => setState(() {}),
          onFilterChanged: _setInboxFilter,
          onSelect: _select,
          onNewNote: _createBlankNote,
          onRetryTask: _retryTask,
          onAction: _handleInboxNoteAction,
          selectedPaths: _selectedInboxPaths,
          onClearSelection: _clearInboxSelection,
          onBulkAction: _handleInboxBulkAction,
        );
      case MdSection.editor:
        return _EditorView(
          selected: _selected,
          controller: _editor,
          pendingAiReview:
              _pendingAiReview != null &&
                  _selected != null &&
                  _pendingAiReview!.notePath == _selected!.path
              ? _pendingAiReview
              : null,
          preview: _preview,
          onPreviewChanged: (value) => setState(() => _preview = value),
          onSave: _saveCurrentEditor,
          onCopy: _copyCurrent,
          onShare: _shareCurrent,
          onOpenLocation: _openCurrentNoteLocation,
          onOrganizeAi: _organizeCurrentEditorWithAi,
          onOcrAllImages: () => _ocrCurrentNoteImages(),
          onOcrImage: (image) => _ocrCurrentNoteImages(imageUrl: image),
          onConfirmPendingAi: _confirmPendingAiReview,
          onCancelPendingWrite: _cancelPendingAiWrite,
          onDismissPendingAi: _dismissPendingAiReview,
          appFlowyEditorKey: _appFlowyEditorKey,
          onInsert: _insertMarkdown,
        );
      case MdSection.apiStudio:
        return _ApiStudioView(
          templates: _templates,
          savedWorkflows: _savedWorkflows,
          creatorSessions: _workflowCreatorSessions,
          onTestTemplate: _testApiTemplate,
          onTestWorkflowDraft: _testWorkflowDraft,
          onInferWorkflowDraft: _inferWorkflowDraftWithAi,
          onSaveDraft: _saveWorkflowDraft,
          onUpdateWorkflowDraft: _updateWorkflowDraft,
          onSaveCreatorSession: _saveWorkflowCreatorSession,
          onDeleteCreatorSession: _deleteWorkflowCreatorSession,
          onWorkflowEnabledChanged: _setWorkflowEnabled,
          onWorkflowPriorityChanged: _setWorkflowPriority,
          onWorkflowDuplicate: _duplicateWorkflow,
          onWorkflowDelete: _deleteWorkflow,
          diagnostics: _workflowDiagnostics,
          debugAdvice: _workflowDebugAdvice,
          debugAdviceKey: _workflowDebugAdviceKey,
          debugging: _debuggingWorkflow,
          onDebugDiagnostics: _debugWorkflowDiagnosticsWithAi,
          initialCreatorType: _apiStudioInitialCreatorType,
          creatorRequestId: _apiStudioCreatorRequestId,
        );
      case MdSection.settings:
        return _SettingsView(
          vaultPath: _vault?.path ?? '',
          permissionStatus: _permissionStatus,
          backupStatus: _backupStatus,
          lastRemoteBackupUrl: _lastRemoteBackupUrl,
          lastS3TestUrl: _lastS3TestUrl,
          lastS3TestMessage: _lastS3TestMessage,
          lastAiTestMessage: _lastAiTestMessage,
          saveStatus: _settingsSaveStatus,
          busy: _busy,
          autoExtractImportedText: _autoExtractImportedText,
          autoOcrImages: _autoOcrImages,
          autoTranscribeAudio: _autoTranscribeAudio,
          autoTranscribeVideo: _autoTranscribeVideo,
          capturedMediaTextPolicy: _capturedMediaTextPolicy,
          autoParseDocuments: _autoParseDocuments,
          autoEnhanceWithAi: _autoEnhanceWithAi,
          apiIdController: _apiIdController,
          apiKeyController: _apiKeyController,
          s3EndpointController: _s3EndpointController,
          s3BucketController: _s3BucketController,
          s3AccessKeyController: _s3AccessKeyController,
          s3SecretKeyController: _s3SecretKeyController,
          s3RegionController: _s3RegionController,
          s3PublicBaseController: _s3PublicBaseController,
          aiBaseUrlController: _aiBaseUrlController,
          aiModelController: _aiModelController,
          aiKeyController: _aiKeyController,
          notePathPatternController: _notePathPatternController,
          onTestAi: _testAiProvider,
          onTestS3: _testS3Provider,
          onExportVault: _exportVaultBackup,
          onBackupVaultToS3: _backupVaultToS3,
          onImportVault: _importVaultBackup,
          onImportVaultFromUrl: _showImportBackupUrlDialog,
          onChooseVault: _chooseVaultDirectory,
          onOpenVault: _openVaultLocation,
          onOpenLatestBackup: _openLatestBackupLocation,
          onCopyVaultPath: _copyVaultPath,
          onAutoExtractImportedTextChanged: _setAutoExtractImportedText,
          onAutoOcrImagesChanged: _setAutoOcrImages,
          onAutoTranscribeAudioChanged: _setAutoTranscribeAudio,
          onAutoTranscribeVideoChanged: _setAutoTranscribeVideo,
          onCapturedMediaTextPolicyChanged: _setCapturedMediaTextPolicy,
          onAutoParseDocumentsChanged: _setAutoParseDocuments,
          onAutoEnhanceWithAiChanged: _setAutoEnhanceWithAi,
          onRequestPermissions: _requestCorePermissions,
          onOpenWorkflowSettings: () => _switchSection(MdSection.apiStudio),
          initialSection: _settingsInitialSection,
        );
    }
  }

  void _switchSection(MdSection section) {
    if (_section == MdSection.settings || _settingsAutoSavePending) {
      unawaited(_flushSettingsAutoSave());
    }
    _closeNavigationDrawer();
    setState(() {
      _section = section;
      _dockCollapsedByScroll = false;
    });
    if (section == MdSection.settings) {
      unawaited(_refreshPermissionStatus());
    }
  }

  void _openSettingsSection(SettingsSection section) {
    if (_section == MdSection.settings || _settingsAutoSavePending) {
      unawaited(_flushSettingsAutoSave());
    }
    _closeNavigationDrawer();
    setState(() {
      _settingsInitialSection = section;
      _section = MdSection.settings;
      _dockCollapsedByScroll = false;
    });
    unawaited(_refreshPermissionStatus());
  }

  void _closeNavigationDrawer() {
    final scaffold = _scaffoldKey.currentState;
    if (scaffold?.isDrawerOpen == true) {
      scaffold!.closeDrawer();
    }
  }

  // ignore: unused_element
  void _openApiStudioCreator(String type) {
    _closeNavigationDrawer();
    setState(() {
      _apiStudioInitialCreatorType = type;
      _apiStudioCreatorRequestId += 1;
      _section = MdSection.apiStudio;
      _dockCollapsedByScroll = false;
    });
  }

  Future<bool> _confirmMissingCapability({
    required String title,
    required String message,
    required String configureLabel,
    required VoidCallback onConfigure,
  }) async {
    if (!mounted) return false;
    final goConfigure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(configureLabel),
          ),
        ],
      ),
    );
    if (goConfigure == true) {
      onConfigure();
      return false;
    }
    _showSnack('已取消，本次没有继续处理');
    return false;
  }

  Future<bool> _ensureAiProviderConfigured(String action) async {
    final ready = aiProviderConfigReady(
      baseUrl: _aiBaseUrlController.text,
      model: _aiModelController.text,
      key: _aiKeyController.text,
    );
    if (ready) return true;
    return _confirmMissingCapability(
      title: 'AI Provider 尚未配置',
      message: '$action 需要可用的 AI Provider。请先填写 Base URL、模型名和 API Key。',
      configureLabel: '去配置 AI',
      onConfigure: () => _openSettingsSection(SettingsSection.ai),
    );
  }

  bool _hasReadyWorkflowForInputKind(String inputKind, {String input = ''}) {
    final normalized = normalizedWorkflowInputKind(inputKind);
    if (normalized == 'link') return true;
    if (normalized == 'image') {
      return aiProviderConfigReady(
        baseUrl: _aiBaseUrlController.text,
        model: _aiModelController.text,
        key: _aiKeyController.text,
      );
    }
    if (normalized == 'pdf' ||
        normalized == 'document' ||
        normalized == 'spreadsheet') {
      return true;
    }
    return false;
  }

  Future<bool> _ensureWorkflowConfigured({
    required String inputKind,
    required String action,
    String input = '',
  }) async {
    if (_hasReadyWorkflowForInputKind(inputKind, input: input)) return true;
    final normalized = normalizedWorkflowInputKind(inputKind);
    final section = normalized == 'image'
        ? SettingsSection.ai
        : SettingsSection.workflow;
    return _confirmMissingCapability(
      title: '${workflowInputKindLabel(inputKind)}服务尚未配置',
      message:
          '$action 需要可用的 ${workflowInputKindLabel(inputKind)} 服务能力。请先在设置中配置对应服务，再回来继续处理。',
      configureLabel: '去配置服务能力',
      onConfigure: () => _openSettingsSection(section),
    );
  }

  Future<bool> _confirmLinkCaptureCapability(String url) async {
    return true;
  }

  Future<bool> _ensureS3Configured(String action) async {
    if (_hasS3Config) return true;
    return _confirmMissingCapability(
      title: 'S3 存储尚未配置',
      message:
          '$action 需要 S3 兼容存储配置。请先填写 Endpoint、Bucket、Access Key 和 Secret Key。',
      configureLabel: '去配置 S3',
      onConfigure: () => _openSettingsSection(SettingsSection.s3),
    );
  }

  void _setInboxFilter(InboxFilter filter) {
    setState(() {
      _section = MdSection.inbox;
      _inboxFilter = filter;
      _dockCollapsedByScroll = false;
    });
  }

  bool _handleDockScrollNotification(ScrollNotification notification) {
    if (_section == MdSection.settings || _dockCollapsedByScroll) {
      return false;
    }
    final isUserDrag =
        notification is ScrollUpdateNotification &&
        notification.dragDetails != null;
    final isUserWheel =
        notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle;
    if (isUserDrag || isUserWheel) {
      setState(() => _dockCollapsedByScroll = true);
    }
    return false;
  }

  void _focusSearch() {
    if (_section != MdSection.inbox) {
      setState(() => _section = MdSection.inbox);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _searchFocusNode.requestFocus();
      }
    });
  }

  void _setMacArticleListWidth(double width) {
    final normalized = width.clamp(240, 460).toDouble();
    _macArticleListWidth = normalized;
    unawaited(
      _safeStorageWrite(
        key: 'mac_article_list_width',
        value: normalized.toStringAsFixed(0),
      ),
    );
  }

  void _saveFromShortcut() {
    if (_section == MdSection.settings) {
      unawaited(_saveSettings(showMessage: true));
      return;
    }
    unawaited(_saveCurrentEditor());
  }

  void _formatEditorShortcut(MarkdownInsertCommand command) {
    if (_section != MdSection.editor) return;
    if (_appFlowyEditorKey.currentState?.applyToolbarCommand(command) != true) {
      _insertMarkdown(command);
    }
  }

  void _showInputSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _paper2,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) {
        return Padding(
          padding: EdgeInsets.only(
            left: 18,
            right: 18,
            top: 18,
            bottom: MediaQuery.of(context).viewInsets.bottom + 18,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '输入链接或正文',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _linkController,
                minLines: 3,
                maxLines: 7,
                decoration: const InputDecoration(
                  hintText: '粘贴小红书、公众号链接，或直接输入文字内容',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: _ink),
                      onPressed: () {
                        Navigator.of(context).pop();
                        _captureText();
                      },
                      icon: const Icon(Symbols.auto_awesome),
                      label: const Text('整理为 Markdown'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  void _insertMarkdown(MarkdownInsertCommand command) {
    _editor.value = applyMarkdownInsertCommand(_editor.value, command);
  }

  void _showSnack(String message) {
    if (!mounted) return;
    showMdAllToast(context, message);
  }
}

final List<_MdAllToastHandle> _mdAllToastHandles = [];

class _MdAllToastHandle {
  late final OverlayEntry entry;
  bool removed = false;

  void remove() {
    if (removed) return;
    removed = true;
    _mdAllToastHandles.remove(this);
    entry.remove();
  }
}

void showMdAllToast(
  BuildContext context,
  String message, {
  IconData icon = Symbols.check,
  Color color = _sage,
}) {
  final overlay = Overlay.maybeOf(context);
  if (overlay == null) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
    return;
  }
  while (_mdAllToastHandles.length >= 3) {
    _mdAllToastHandles.first.remove();
  }
  final handle = _MdAllToastHandle();
  final index = _mdAllToastHandles.length;
  handle.entry = OverlayEntry(
    builder: (context) => _MdAllToastOverlay(
      message: message,
      icon: icon,
      color: color,
      verticalOffset: index * 64.0,
      onDismissed: handle.remove,
    ),
  );
  _mdAllToastHandles.add(handle);
  overlay.insert(handle.entry);
}

class _MdAllToastOverlay extends StatefulWidget {
  const _MdAllToastOverlay({
    required this.message,
    required this.icon,
    required this.color,
    required this.verticalOffset,
    required this.onDismissed,
  });

  final String message;
  final IconData icon;
  final Color color;
  final double verticalOffset;
  final VoidCallback onDismissed;

  @override
  State<_MdAllToastOverlay> createState() => _MdAllToastOverlayState();
}

class _MdAllToastOverlayState extends State<_MdAllToastOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<Offset> _offset;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      reverseDuration: const Duration(milliseconds: 220),
    );
    _offset = Tween<Offset>(
      begin: const Offset(0.18, 0),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));
    _opacity = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _controller.forward();
    Future<void>.delayed(const Duration(milliseconds: 2500), () async {
      if (!mounted) return;
      await _controller.reverse();
      if (mounted) widget.onDismissed();
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top + 56 + widget.verticalOffset;
    return Positioned(
      top: top,
      right: 16,
      child: SafeArea(
        child: SlideTransition(
          position: _offset,
          child: FadeTransition(
            opacity: _opacity,
            child: Material(
              color: Colors.transparent,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 320),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: _paper2,
                  border: Border.all(color: _line),
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.12),
                      blurRadius: 20,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: widget.color.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(widget.icon, size: 13, color: widget.color),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        widget.message,
                        style: const TextStyle(
                          fontSize: 12,
                          color: _ink,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.status,
    required this.busy,
    required this.searchController,
    required this.searchFocusNode,
    required this.onSearchChanged,
    required this.onMenu,
    required this.onSettings,
    this.showMenuButton = true,
  });

  final String status;
  final bool busy;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onMenu;
  final VoidCallback onSettings;
  final bool showMenuButton;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 680;
        return Container(
          height: compact ? 56 : 48,
          padding: EdgeInsets.symmetric(horizontal: compact ? 10 : 16),
          decoration: const BoxDecoration(
            color: _paper,
            border: Border(bottom: BorderSide(color: _line)),
          ),
          child: compact
              ? Row(
                  children: [
                    if (showMenuButton) ...[
                      IconButton(
                        onPressed: onMenu,
                        icon: const Icon(Symbols.menu),
                        tooltip: '打开菜单',
                      ),
                      const SizedBox(width: 8),
                    ],
                    const Expanded(
                      child: Text(
                        '收件箱',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    if (busy)
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    const SizedBox(width: 8),
                    IconButton(
                      onPressed: onSettings,
                      icon: const Icon(Symbols.settings, size: 20),
                      tooltip: '设置',
                    ),
                  ],
                )
              : Stack(
                  alignment: Alignment.center,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (showMenuButton) ...[
                            IconButton(
                              onPressed: onMenu,
                              icon: const Icon(Symbols.menu),
                              tooltip: '打开菜单',
                            ),
                            const SizedBox(width: 8),
                          ],
                          const _AppMark(size: 24),
                          const SizedBox(width: 10),
                          const Text(
                            'mdAll',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: constraints.maxWidth < 880 ? 300 : 360,
                      height: 30,
                      child: TextField(
                        controller: searchController,
                        focusNode: searchFocusNode,
                        onChanged: onSearchChanged,
                        textInputAction: TextInputAction.search,
                        style: const TextStyle(fontSize: 12),
                        decoration: InputDecoration(
                          hintText: '搜索笔记、标签、内容...',
                          prefixIcon: const Icon(Symbols.search, size: 16),
                          isDense: true,
                          filled: true,
                          fillColor: Colors.black.withValues(alpha: 0.035),
                          contentPadding: EdgeInsets.zero,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(7),
                            borderSide: BorderSide.none,
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(7),
                            borderSide: const BorderSide(
                              color: _accentSoft,
                              width: 2,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (busy)
                            const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          if (busy) const SizedBox(width: 10),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 140),
                            child: Text(
                              status,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                              style: const TextStyle(
                                color: _sage,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            onPressed: onSettings,
                            icon: const Icon(Symbols.settings, size: 20),
                            tooltip: '设置',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}

class _SideMenu extends StatelessWidget {
  const _SideMenu({
    required this.section,
    required this.filter,
    required this.items,
    required this.onChange,
    required this.onFilterChange,
    required this.onOpenSettingsSection,
  });

  final MdSection section;
  final InboxFilter filter;
  final List<CaptureItem> items;
  final ValueChanged<MdSection> onChange;
  final ValueChanged<InboxFilter> onFilterChange;
  final ValueChanged<SettingsSection> onOpenSettingsSection;

  int _countFor(InboxFilter next) {
    return filterCaptureItems(items, '', filter: next).length;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 220,
      decoration: const BoxDecoration(
        color: _paper,
        border: Border(right: BorderSide(color: _line)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                height: 34,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: _paper2,
                  border: Border.all(color: _line),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Row(
                  children: [
                    _AppMark(size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'mdAll Vault',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Text('⌘', style: TextStyle(color: Color(0xFF8A8A8A))),
                  ],
                ),
              ),
              const SizedBox(height: 22),
              Expanded(
                child: ListView(
                  children: [
                    const _NavSectionTitle('库'),
                    MdAllNavButton(
                      icon: Symbols.inbox,
                      label: '收件箱',
                      active: section == MdSection.inbox && filter.isDefault,
                      badge: items.length.toString(),
                      onTap: () => onFilterChange(const InboxFilter()),
                    ),
                    MdAllNavButton(
                      icon: Symbols.star,
                      label: '星标',
                      active: filter.starredOnly,
                      onTap: () =>
                          onFilterChange(const InboxFilter(starredOnly: true)),
                    ),
                    MdAllNavButton(
                      icon: Symbols.today,
                      label: '今日',
                      active: filter.todayOnly,
                      badge: _countFor(
                        const InboxFilter(todayOnly: true),
                      ).toString(),
                      onTap: () =>
                          onFilterChange(const InboxFilter(todayOnly: true)),
                    ),
                    MdAllNavButton(
                      icon: Symbols.sell,
                      label: '标签',
                      active: filter.tag.isNotEmpty,
                      onTap: () => onFilterChange(const InboxFilter(tag: '剪藏')),
                    ),
                    const _MenuDivider(),
                    const _NavSectionTitle('来源'),
                    MdAllNavButton(
                      brand: PlatformBrand.xiaohongshu,
                      label: '小红书',
                      active: filter.source == '小红书',
                      badge: _countFor(
                        const InboxFilter(source: '小红书'),
                      ).toString(),
                      onTap: () =>
                          onFilterChange(const InboxFilter(source: '小红书')),
                    ),
                    MdAllNavButton(
                      brand: PlatformBrand.wechat,
                      label: '微信',
                      active: filter.source == '微信',
                      badge: _countFor(
                        const InboxFilter(source: '微信'),
                      ).toString(),
                      onTap: () =>
                          onFilterChange(const InboxFilter(source: '微信')),
                    ),
                    MdAllNavButton(
                      brand: PlatformBrand.zhihu,
                      label: '知乎',
                      active: filter.source == '知乎',
                      badge: _countFor(
                        const InboxFilter(source: '知乎'),
                      ).toString(),
                      onTap: () =>
                          onFilterChange(const InboxFilter(source: '知乎')),
                    ),
                    MdAllNavButton(
                      icon: Symbols.public,
                      label: '网页剪藏',
                      active: filter.source == '网页剪藏',
                      badge: _countFor(
                        const InboxFilter(source: '网页剪藏'),
                      ).toString(),
                      onTap: () =>
                          onFilterChange(const InboxFilter(source: '网页剪藏')),
                    ),
                    MdAllNavButton(
                      icon: Symbols.podcasts,
                      label: '小宇宙',
                      active: filter.source == '小宇宙',
                      badge: _countFor(
                        const InboxFilter(source: '小宇宙'),
                      ).toString(),
                      onTap: () =>
                          onFilterChange(const InboxFilter(source: '小宇宙')),
                    ),
                    MdAllNavButton(
                      icon: Symbols.forum,
                      label: '即刻',
                      active: filter.source == '即刻',
                      badge: _countFor(
                        const InboxFilter(source: '即刻'),
                      ).toString(),
                      onTap: () =>
                          onFilterChange(const InboxFilter(source: '即刻')),
                    ),
                    const _MenuDivider(),
                    const _NavSectionTitle('文件夹'),
                    MdAllNavButton(
                      icon: Symbols.folder,
                      label: 'Clippings',
                      active: filter.folder == 'Clippings',
                      badge: _countFor(
                        const InboxFilter(folder: 'Clippings'),
                      ).toString(),
                      onTap: () => onFilterChange(
                        const InboxFilter(folder: 'Clippings'),
                      ),
                    ),
                    MdAllNavButton(
                      icon: Symbols.music_note,
                      label: 'Audio',
                      active: filter.folder == 'Audio',
                      badge: _countFor(
                        const InboxFilter(folder: 'Audio'),
                      ).toString(),
                      onTap: () =>
                          onFilterChange(const InboxFilter(folder: 'Audio')),
                    ),
                    MdAllNavButton(
                      icon: Symbols.picture_as_pdf,
                      label: 'PDFs',
                      active: filter.folder == 'PDFs',
                      badge: _countFor(
                        const InboxFilter(folder: 'PDFs'),
                      ).toString(),
                      onTap: () =>
                          onFilterChange(const InboxFilter(folder: 'PDFs')),
                    ),
                    MdAllNavButton(
                      icon: Symbols.edit_note,
                      label: 'Daily',
                      active: filter.folder == 'Daily',
                      badge: _countFor(
                        const InboxFilter(folder: 'Daily'),
                      ).toString(),
                      onTap: () =>
                          onFilterChange(const InboxFilter(folder: 'Daily')),
                    ),
                    MdAllNavButton(
                      icon: Symbols.archive,
                      label: 'Archive',
                      active: filter.folder == 'Archive',
                      badge: _countFor(
                        const InboxFilter(folder: 'Archive'),
                      ).toString(),
                      onTap: () =>
                          onFilterChange(const InboxFilter(folder: 'Archive')),
                    ),
                    const _MenuDivider(),
                    const _NavSectionTitle('工具'),
                    MdAllNavButton(
                      icon: Symbols.extension,
                      label: '服务能力',
                      active:
                          section == MdSection.settings &&
                          filter == const InboxFilter(),
                      onTap: () =>
                          onOpenSettingsSection(SettingsSection.workflow),
                    ),
                    MdAllNavButton(
                      icon: Symbols.cloud,
                      label: 'S3 存储',
                      active: section == MdSection.settings,
                      onTap: () => onOpenSettingsSection(SettingsSection.s3),
                    ),
                    MdAllNavButton(
                      icon: Symbols.smart_toy,
                      label: 'AI 设置',
                      active: section == MdSection.settings,
                      onTap: () => onOpenSettingsSection(SettingsSection.ai),
                    ),
                    MdAllNavButton(
                      icon: Symbols.settings,
                      label: '设置',
                      active: section == MdSection.settings,
                      onTap: () => onOpenSettingsSection(SettingsSection.vault),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppMark extends StatelessWidget {
  const _AppMark({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _sage,
        borderRadius: BorderRadius.circular(size * 0.25),
      ),
      child: Text(
        'm',
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.48,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _NavSectionTitle extends StatelessWidget {
  const _NavSectionTitle(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 12, 6, 6),
      child: Text(
        label,
        style: const TextStyle(
          color: Color(0xFF8A8A8A),
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _MenuDivider extends StatelessWidget {
  const _MenuDivider();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 10),
      child: Divider(height: 1, color: _line),
    );
  }
}

enum PlatformBrand {
  xiaohongshu,
  zhihu,
  wechat,
  bilibili,
  douban,
  weibo,
  douyin,
}

class PlatformBrandIcon extends StatelessWidget {
  const PlatformBrandIcon({
    super.key,
    required this.brand,
    this.size = 18,
    this.color,
  });

  final PlatformBrand brand;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      'assets/brand_icons/${_brandAssetName(brand)}.svg',
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(
        color ?? _brandColor(brand),
        BlendMode.srcIn,
      ),
    );
  }

  static String _brandAssetName(PlatformBrand brand) => switch (brand) {
    PlatformBrand.xiaohongshu => 'xiaohongshu',
    PlatformBrand.zhihu => 'zhihu',
    PlatformBrand.wechat => 'wechat',
    PlatformBrand.bilibili => 'bilibili',
    PlatformBrand.douban => 'douban',
    PlatformBrand.weibo => 'sinaweibo',
    PlatformBrand.douyin => 'tiktok',
  };

  static Color _brandColor(PlatformBrand brand) => switch (brand) {
    PlatformBrand.xiaohongshu => const Color(0xFFFF2442),
    PlatformBrand.zhihu => const Color(0xFF0084FF),
    PlatformBrand.wechat => const Color(0xFF07C160),
    PlatformBrand.bilibili => const Color(0xFF00A1D6),
    PlatformBrand.douban => const Color(0xFF2E963D),
    PlatformBrand.weibo => const Color(0xFFE6162D),
    PlatformBrand.douyin => const Color(0xFF111111),
  };
}

PlatformBrand? platformBrandFromSource(String source) {
  final value = source.toLowerCase();
  if (value.contains('xiaohongshu') || value.contains('小红书')) {
    return PlatformBrand.xiaohongshu;
  }
  if (value.contains('zhihu') || value.contains('知乎')) {
    return PlatformBrand.zhihu;
  }
  if (value.contains('wechat') ||
      value.contains('weixin') ||
      value.contains('微信') ||
      value.contains('公众号')) {
    return PlatformBrand.wechat;
  }
  if (value.contains('bilibili') || value.contains('b站')) {
    return PlatformBrand.bilibili;
  }
  if (value.contains('douban') || value.contains('豆瓣')) {
    return PlatformBrand.douban;
  }
  if (value.contains('weibo') || value.contains('微博')) {
    return PlatformBrand.weibo;
  }
  if (value.contains('douyin') || value.contains('抖音')) {
    return PlatformBrand.douyin;
  }
  return null;
}

class MdAllNavButton extends StatefulWidget {
  const MdAllNavButton({
    super.key,
    this.icon,
    this.brand,
    required this.label,
    required this.active,
    required this.onTap,
    this.badge,
  });

  final IconData? icon;
  final PlatformBrand? brand;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final String? badge;

  @override
  State<MdAllNavButton> createState() => _MdAllNavButtonState();
}

class _MdAllNavButtonState extends State<MdAllNavButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(8),
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          splashColor: _surfaceHover,
          highlightColor: _surfaceHover,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 80),
            curve: Curves.easeOutCubic,
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: widget.active
                  ? _accentSoft
                  : (_hovered ? _surfaceHover : _paper2),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Row(
              children: [
                if (widget.brand != null)
                  PlatformBrandIcon(
                    brand: widget.brand!,
                    size: 17,
                    color: widget.active ? _sage : null,
                  )
                else
                  Icon(
                    widget.icon ?? Symbols.circle,
                    color: widget.active ? _sage : const Color(0xFF5C5C5C),
                    size: 18,
                  ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: widget.active ? _sage : _ink,
                      fontSize: 13,
                      fontWeight: widget.active
                          ? FontWeight.w800
                          : FontWeight.w600,
                    ),
                  ),
                ),
                if (widget.badge != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: widget.active ? _sage : _surfaceHover,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      widget.badge!,
                      style: TextStyle(
                        color: widget.active ? Colors.white : _sage,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HoverableCard extends StatefulWidget {
  const _HoverableCard({
    required this.child,
    required this.onTap,
    required this.selected,
  });

  final Widget child;
  final VoidCallback onTap;
  final bool selected;

  @override
  State<_HoverableCard> createState() => _HoverableCardState();
}

class _HoverableCardState extends State<_HoverableCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: widget.selected
                ? const Color(0xFFEAEDE7)
                : (_hovered ? const Color(0xFFFFFEFA) : _paper2),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: widget.selected
                  ? _sage
                  : (_hovered ? const Color(0xFFD6D1C7) : _line),
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: widget.onTap,
              borderRadius: BorderRadius.circular(8),
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              splashColor: _surfaceHover,
              highlightColor: _surfaceHover,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

class _InboxView extends StatelessWidget {
  const _InboxView({
    required this.items,
    required this.tasks,
    required this.diagnostics,
    required this.totalCount,
    required this.filter,
    required this.selected,
    required this.searchController,
    required this.searchFocusNode,
    required this.onSearchChanged,
    required this.onFilterChanged,
    required this.onSelect,
    required this.onNewNote,
    required this.onRetryTask,
    required this.onAction,
    required this.selectedPaths,
    required this.onClearSelection,
    required this.onBulkAction,
  });

  final List<CaptureItem> items;
  final List<ProcessingTask> tasks;
  final List<WorkflowRunDiagnostic> diagnostics;
  final int totalCount;
  final InboxFilter filter;
  final CaptureItem? selected;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<InboxFilter> onFilterChanged;
  final ValueChanged<CaptureItem> onSelect;
  final VoidCallback onNewNote;
  final ValueChanged<ProcessingTask> onRetryTask;
  final Future<void> Function(CaptureItem item, InboxNoteAction action)
  onAction;
  final Set<String> selectedPaths;
  final VoidCallback onClearSelection;
  final Future<void> Function(List<CaptureItem> items, InboxNoteAction action)
  onBulkAction;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      key: const ValueKey('inbox'),
      builder: (context, constraints) {
        final wide = constraints.maxWidth > 860;
        return Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: wide
              ? Row(
                  children: [
                    Expanded(flex: 5, child: _list(context)),
                    const SizedBox(width: 14),
                    Expanded(flex: 6, child: _preview(selected)),
                  ],
                )
              : _mobileList(context),
        );
      },
    );
  }

  Widget _mobileList(BuildContext context) {
    final searching = searchController.text.trim().isNotEmpty;
    return Column(
      key: const ValueKey('mobile-inbox-list'),
      children: [
        SizedBox(
          height: 46,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 6),
            children: [
              _FilterPill(
                label: '全部',
                active: filter.status == InboxStatusFilter.all,
                onTap: () => onFilterChanged(
                  filter.copyWith(status: InboxStatusFilter.all),
                ),
              ),
              _FilterPill(
                label: '待确认',
                active: filter.status == InboxStatusFilter.pending,
                onTap: () => onFilterChanged(
                  filter.copyWith(status: InboxStatusFilter.pending),
                ),
              ),
              _FilterPill(
                label: '处理中',
                active: filter.status == InboxStatusFilter.processing,
                onTap: () => onFilterChanged(
                  filter.copyWith(status: InboxStatusFilter.processing),
                ),
              ),
              _FilterPill(
                label: '已保存',
                active: filter.status == InboxStatusFilter.saved,
                onTap: () => onFilterChanged(
                  filter.copyWith(status: InboxStatusFilter.saved),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? Center(
                  child: Text(
                    searching ? '没有找到匹配笔记' : '还没有剪藏内容',
                    style: const TextStyle(color: Color(0xFF8A8A8A)),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(0, 8, 0, 96),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    return _InboxActionSurface(
                      item: item,
                      onAction: onAction,
                      child: _AndroidArticleListItem(
                        item: item,
                        onTap: () => onSelect(item),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _list(BuildContext context) {
    final searching = searchController.text.trim().isNotEmpty;
    return ListView(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Expanded(
              child: _SectionHeading(
                title: 'Vault 笔记',
                subtitle: '普通模式只看结果，不显示 API、JSON 或处理管线。',
              ),
            ),
            const SizedBox(width: 10),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: FilledButton.icon(
                onPressed: onNewNote,
                icon: const Icon(Symbols.note_add, size: 18),
                label: const Text('新建 Markdown'),
              ),
            ),
          ],
        ),
        if (tasks.isNotEmpty) ...[
          _RecentTasksPanel(
            tasks: tasks,
            diagnostics: diagnostics,
            onRetry: onRetryTask,
          ),
          const SizedBox(height: 10),
        ],
        TextField(
          controller: searchController,
          focusNode: searchFocusNode,
          onChanged: onSearchChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: '搜索 Vault',
            hintText: '标题、正文、标签、来源、附件',
            prefixIcon: const Icon(Symbols.search),
            suffixIcon: searching
                ? IconButton(
                    tooltip: '清空搜索',
                    icon: const Icon(Symbols.close),
                    onPressed: () {
                      searchController.clear();
                      onSearchChanged('');
                    },
                  )
                : null,
          ),
        ),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            searching
                ? '找到 ${items.length} / $totalCount 篇'
                : '共 $totalCount 篇',
            style: const TextStyle(
              color: Color(0xFF667067),
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (selectedPaths.isNotEmpty) ...[
          _InboxBulkActionBar(
            selectedItems: selectedItemsFromPaths(items, selectedPaths),
            onClear: onClearSelection,
            onAction: onBulkAction,
          ),
          const SizedBox(height: 10),
        ],
        if (items.isEmpty)
          Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    searching ? Symbols.search_off : Symbols.all_inbox,
                    color: _sage,
                    size: 34,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    searching ? '没有找到匹配笔记' : '还没有剪藏内容',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    searching
                        ? '换一个关键词，或清空搜索回到最近剪藏。'
                        : '从底部 Dock 开始：粘贴小红书或公众号链接、上传文件、读取剪贴板，mdAll 会把内容整理成 Markdown 并保存到本地 Vault。',
                    style: const TextStyle(
                      color: Color(0xFF667067),
                      height: 1.55,
                    ),
                  ),
                ],
              ),
            ),
          ),
        for (final item in items)
          _InboxActionSurface(
            item: item,
            onAction: onAction,
            child: _HoverableCard(
              selected:
                  selected?.id == item.id || selectedPaths.contains(item.path),
              onTap: () => onSelect(item),
              child: _InboxListItem(
                item: item,
                selected:
                    selected?.id == item.id ||
                    selectedPaths.contains(item.path),
              ),
            ),
          ),
      ],
    );
  }

  Widget _preview(CaptureItem? item) {
    if (item == null) {
      return const Card(child: Center(child: Text('从左侧选择一篇笔记')));
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.title,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            Text(
              item.summary,
              style: const TextStyle(color: Color(0xFF59615B), height: 1.55),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final tag in item.tags)
                  Chip(label: Text(tag), visualDensity: VisualDensity.compact),
              ],
            ),
            const Divider(height: 28),
            const Text('附件', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            if (item.attachments.isEmpty)
              const Text('暂无附件', style: TextStyle(color: Color(0xFF777777))),
            for (final attachment in item.attachments.take(6))
              Text(
                '• ${attachmentDisplayLabel(attachment)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            const Divider(height: 28),
            Expanded(
              child: Markdown(
                data: markdownPreviewDisplayBody(item.markdown),
                selectable: true,
                padding: EdgeInsets.zero,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MacInboxEditorShell extends StatefulWidget {
  const _MacInboxEditorShell({
    required this.items,
    required this.totalCount,
    required this.filter,
    required this.selected,
    required this.searchController,
    required this.searchFocusNode,
    required this.onSearchChanged,
    required this.onFilterChanged,
    required this.onSelect,
    required this.onSettings,
    required this.initialListWidth,
    required this.onListWidthChanged,
    required this.onNewNote,
    required this.selectedPaths,
    required this.onClearSelection,
    required this.onBulkAction,
    required this.onAction,
    required this.editor,
  });

  final List<CaptureItem> items;
  final int totalCount;
  final InboxFilter filter;
  final CaptureItem? selected;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<InboxFilter> onFilterChanged;
  final ValueChanged<CaptureItem> onSelect;
  final VoidCallback onSettings;
  final double initialListWidth;
  final ValueChanged<double> onListWidthChanged;
  final VoidCallback onNewNote;
  final Set<String> selectedPaths;
  final VoidCallback onClearSelection;
  final Future<void> Function(List<CaptureItem> items, InboxNoteAction action)
  onBulkAction;
  final Future<void> Function(CaptureItem item, InboxNoteAction action)
  onAction;
  final Widget editor;

  @override
  State<_MacInboxEditorShell> createState() => _MacInboxEditorShellState();
}

class _MacInboxEditorShellState extends State<_MacInboxEditorShell> {
  late double _listWidth;

  @override
  void initState() {
    super.initState();
    _listWidth = widget.initialListWidth;
  }

  @override
  void didUpdateWidget(covariant _MacInboxEditorShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialListWidth != widget.initialListWidth) {
      _listWidth = widget.initialListWidth;
    }
  }

  @override
  Widget build(BuildContext context) {
    final searching = widget.searchController.text.trim().isNotEmpty;
    return Column(
      children: [
        _TopBar(
          status: searching
              ? '找到 ${widget.items.length} / ${widget.totalCount} 篇'
              : '${widget.totalCount} 篇笔记',
          busy: false,
          searchController: widget.searchController,
          searchFocusNode: widget.searchFocusNode,
          onSearchChanged: widget.onSearchChanged,
          onMenu: () {},
          onSettings: widget.onSettings,
          showMenuButton: false,
        ),
        Expanded(
          child: Row(
            children: [
              SizedBox(width: _listWidth, child: _articleList(searching)),
              _ColumnResizer(
                onDragDelta: (delta) {
                  setState(() {
                    _listWidth = (_listWidth + delta).clamp(240, 460);
                    widget.onListWidthChanged(_listWidth);
                  });
                },
              ),
              Expanded(child: widget.editor),
            ],
          ),
        ),
      ],
    );
  }

  Widget _articleList(bool searching) {
    return Container(
      decoration: const BoxDecoration(
        color: _paper2,
        border: Border(right: BorderSide(color: _line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 14, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '收件箱',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        searching
                            ? '找到 ${widget.items.length} / ${widget.totalCount} 篇'
                            : '${widget.totalCount} 篇待整理',
                        style: const TextStyle(
                          color: Color(0xFF5C5C5C),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: '新建 Markdown',
                  onPressed: widget.onNewNote,
                  icon: const Icon(Symbols.add, size: 20),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 34,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                _FilterPill(
                  label: '全部',
                  active: widget.filter.status == InboxStatusFilter.all,
                  onTap: () => widget.onFilterChanged(
                    widget.filter.copyWith(status: InboxStatusFilter.all),
                  ),
                ),
                _FilterPill(
                  label: '待确认',
                  active: widget.filter.status == InboxStatusFilter.pending,
                  onTap: () => widget.onFilterChanged(
                    widget.filter.copyWith(status: InboxStatusFilter.pending),
                  ),
                ),
                _FilterPill(
                  label: '处理中',
                  active: widget.filter.status == InboxStatusFilter.processing,
                  onTap: () => widget.onFilterChanged(
                    widget.filter.copyWith(
                      status: InboxStatusFilter.processing,
                    ),
                  ),
                ),
                _FilterPill(
                  label: '已保存',
                  active: widget.filter.status == InboxStatusFilter.saved,
                  onTap: () => widget.onFilterChanged(
                    widget.filter.copyWith(status: InboxStatusFilter.saved),
                  ),
                ),
              ],
            ),
          ),
          if (widget.selectedPaths.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(10),
              child: _InboxBulkActionBar(
                selectedItems: selectedItemsFromPaths(
                  widget.items,
                  widget.selectedPaths,
                ),
                onClear: widget.onClearSelection,
                onAction: widget.onBulkAction,
              ),
            ),
          Expanded(
            child: widget.items.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(22),
                      child: Text(
                        searching ? '没有找到匹配笔记' : '从底部 Dock 开始收集内容',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Color(0xFF8A8A8A)),
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(10, 8, 10, 110),
                    itemCount: widget.items.length,
                    itemBuilder: (context, index) {
                      final item = widget.items[index];
                      return _InboxActionSurface(
                        item: item,
                        onAction: widget.onAction,
                        child: _MacArticleListTile(
                          item: item,
                          selected:
                              widget.selected?.id == item.id ||
                              widget.selectedPaths.contains(item.path),
                          onTap: () => widget.onSelect(item),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _ColumnResizer extends StatefulWidget {
  const _ColumnResizer({required this.onDragDelta});

  final ValueChanged<double> onDragDelta;

  @override
  State<_ColumnResizer> createState() => _ColumnResizerState();
}

class _ColumnResizerState extends State<_ColumnResizer> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (details) =>
            widget.onDragDelta(details.delta.dx),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          width: 5,
          color: _hovered ? _sage : Colors.transparent,
        ),
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ActionChip(
        visualDensity: VisualDensity.compact,
        side: BorderSide(color: active ? _ink : _line),
        backgroundColor: active ? _ink : Colors.transparent,
        labelStyle: TextStyle(
          color: active ? Colors.white : const Color(0xFF5C5C5C),
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
        label: Text(label),
        onPressed: onTap,
      ),
    );
  }
}

class _MacArticleListTile extends StatefulWidget {
  const _MacArticleListTile({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final CaptureItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_MacArticleListTile> createState() => _MacArticleListTileState();
}

class _MacArticleListTileState extends State<_MacArticleListTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final brand = platformBrandFromSource(widget.item.source);
    final processing = widget.item.status.contains('处理');
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: widget.selected
                ? _accentSoft
                : (_hovered ? _surfaceHover : _paper2),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: widget.selected
                  ? _sage.withValues(alpha: 0.24)
                  : (_hovered ? _line : _paper2),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (brand != null)
                    PlatformBrandIcon(brand: brand, size: 16)
                  else
                    const Icon(Symbols.public, size: 16, color: _sage),
                  if (processing) ...[
                    const SizedBox(width: 8),
                    const _ProcessingDot(),
                  ],
                  const Spacer(),
                  Text(
                    processing
                        ? '处理中'
                        : DateFormat('H:mm').format(widget.item.createdAt),
                    style: const TextStyle(
                      color: Color(0xFF8A8A8A),
                      fontSize: 11,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                widget.item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: widget.selected ? _sage : _ink,
                  fontWeight: FontWeight.w900,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                widget.item.summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF5C5C5C),
                  fontSize: 12,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 5,
                children: [
                  for (final tag in widget.item.tags.take(3))
                    _CompactTag(label: tag),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AndroidArticleListItem extends StatelessWidget {
  const _AndroidArticleListItem({required this.item, required this.onTap});

  final CaptureItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final brand = platformBrandFromSource(item.source);
    return Material(
      color: _paper2,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: _line)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: _accentSoft,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: brand == null
                        ? const Icon(Symbols.public, size: 15, color: _sage)
                        : PlatformBrandIcon(brand: brand, size: 15),
                  ),
                  const Spacer(),
                  Text(
                    DateFormat('M-d H:mm').format(item.createdAt),
                    style: const TextStyle(
                      color: Color(0xFF8A8A8A),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  height: 1.25,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                item.summary,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFF5C5C5C), height: 1.35),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final tag in item.tags.take(3)) _CompactTag(label: tag),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProcessingDot extends StatefulWidget {
  const _ProcessingDot();

  @override
  State<_ProcessingDot> createState() => _ProcessingDotState();
}

class _ProcessingDotState extends State<_ProcessingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.35, end: 1).animate(_controller),
      child: Container(
        width: 6,
        height: 6,
        decoration: const BoxDecoration(
          color: Color(0xFFF5A623),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

class _InboxBulkActionBar extends StatelessWidget {
  const _InboxBulkActionBar({
    required this.selectedItems,
    required this.onClear,
    required this.onAction,
  });

  final List<CaptureItem> selectedItems;
  final VoidCallback onClear;
  final Future<void> Function(List<CaptureItem> items, InboxNoteAction action)
  onAction;

  @override
  Widget build(BuildContext context) {
    final enabled = selectedItems.isNotEmpty;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0xFFECE8DC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _line),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            '已选择 ${selectedItems.length} 篇',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: Color(0xFF59615B),
            ),
          ),
          _BulkActionButton(
            enabled: enabled,
            action: InboxNoteAction.copyMarkdown,
            onAction: () =>
                onAction(selectedItems, InboxNoteAction.copyMarkdown),
          ),
          _BulkActionButton(
            enabled: enabled,
            action: InboxNoteAction.share,
            onAction: () => onAction(selectedItems, InboxNoteAction.share),
          ),
          _BulkActionButton(
            enabled: enabled,
            action: InboxNoteAction.archive,
            onAction: () => onAction(selectedItems, InboxNoteAction.archive),
          ),
          _BulkActionButton(
            enabled: enabled,
            action: InboxNoteAction.delete,
            onAction: () => onAction(selectedItems, InboxNoteAction.delete),
          ),
          TextButton.icon(
            onPressed: onClear,
            icon: const Icon(Symbols.close),
            label: const Text('取消选择'),
          ),
        ],
      ),
    );
  }
}

class _BulkActionButton extends StatelessWidget {
  const _BulkActionButton({
    required this.enabled,
    required this.action,
    required this.onAction,
  });

  final bool enabled;
  final InboxNoteAction action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final destructive = action == InboxNoteAction.delete;
    final child = Text(inboxNoteActionLabel(action));
    if (destructive) {
      return OutlinedButton.icon(
        onPressed: enabled ? onAction : null,
        icon: Icon(inboxNoteActionIcon(action), size: 18),
        label: child,
      );
    }
    return FilledButton.tonalIcon(
      onPressed: enabled ? onAction : null,
      icon: Icon(inboxNoteActionIcon(action), size: 18),
      label: child,
    );
  }
}

class _InboxActionSurface extends StatelessWidget {
  const _InboxActionSurface({
    required this.item,
    required this.onAction,
    required this.child,
  });

  final CaptureItem item;
  final Future<void> Function(CaptureItem item, InboxNoteAction action)
  onAction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final surface = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapDown: (details) =>
          _showActionMenu(context, details.globalPosition),
      onLongPressStart: (details) =>
          _showActionMenu(context, details.globalPosition),
      child: child,
    );

    if (defaultTargetPlatform != TargetPlatform.android) {
      return surface;
    }
    return Dismissible(
      key: ValueKey('inbox-action-${item.id}'),
      direction: DismissDirection.horizontal,
      confirmDismiss: (direction) async {
        final action = direction == DismissDirection.startToEnd
            ? InboxNoteAction.archive
            : InboxNoteAction.delete;
        await onAction(item, action);
        return false;
      },
      background: const _SwipeActionBackground(
        alignment: Alignment.centerLeft,
        color: _sage,
        icon: Symbols.archive,
        label: '归档',
      ),
      secondaryBackground: const _SwipeActionBackground(
        alignment: Alignment.centerRight,
        color: _rust,
        icon: Symbols.delete,
        label: '删除',
      ),
      child: surface,
    );
  }

  Future<void> _showActionMenu(BuildContext context, Offset position) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final selected = await showMenu<InboxNoteAction>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(position.dx, position.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        for (final action in inboxNoteMenuActions)
          PopupMenuItem(
            value: action,
            child: Row(
              children: [
                Icon(inboxNoteActionIcon(action), size: 20),
                const SizedBox(width: 10),
                Text(inboxNoteActionLabel(action)),
              ],
            ),
          ),
      ],
    );
    if (selected != null) {
      await onAction(item, selected);
    }
  }
}

class _SwipeActionBackground extends StatelessWidget {
  const _SwipeActionBackground({
    required this.alignment,
    required this.color,
    required this.icon,
    required this.label,
  });

  final Alignment alignment;
  final Color color;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 18),
      alignment: alignment,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: _paper),
          const SizedBox(width: 6),
          Text(
            label,
            style: const TextStyle(color: _paper, fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }
}

class _InboxListItem extends StatelessWidget {
  const _InboxListItem({required this.item, required this.selected});

  final CaptureItem item;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final image = firstImageAttachment(item.attachments);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _InboxThumbnail(
            image: image,
            source: item.source,
            selected: selected,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 4),
                Text(
                  item.summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF59615B),
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 7),
                Wrap(
                  spacing: 6,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _CompactMeta(
                      icon: Symbols.public,
                      text: platformDisplayName(item.source),
                    ),
                    _CompactMeta(
                      icon: Symbols.schedule,
                      text: DateFormat('MM-dd HH:mm').format(item.createdAt),
                    ),
                    if (item.attachments.isNotEmpty)
                      _CompactMeta(
                        icon: Symbols.attach_file,
                        text: '${item.attachments.length}',
                      ),
                    for (final tag in item.tags.take(2))
                      _CompactTag(label: tag),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(Symbols.chevron_right, size: 20, color: Color(0xFF7A817B)),
        ],
      ),
    );
  }
}

class _InboxThumbnail extends StatelessWidget {
  const _InboxThumbnail({
    required this.image,
    required this.source,
    required this.selected,
  });

  final String? image;
  final String source;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final icon = platformIcon(source);
    final brand = platformBrandFromSource(source);
    final imageUrl = image;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 58,
        height: 58,
        alignment: Alignment.center,
        color: selected ? _accentSoft : _surfaceHover,
        child: imageUrl == null
            ? brand == null
                  ? Icon(icon, color: _sage, size: 27)
                  : PlatformBrandIcon(brand: brand, size: 28)
            : Image.network(
                imageUrl,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => brand == null
                    ? Icon(icon, color: _sage, size: 27)
                    : PlatformBrandIcon(brand: brand, size: 28),
              ),
      ),
    );
  }
}

class _CompactMeta extends StatelessWidget {
  const _CompactMeta({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: const Color(0xFF667067)),
        const SizedBox(width: 3),
        Text(
          text,
          style: const TextStyle(
            color: Color(0xFF667067),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _CompactTag extends StatelessWidget {
  const _CompactTag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFECE8DC),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
      ),
    );
  }
}

class _RecentTasksPanel extends StatelessWidget {
  const _RecentTasksPanel({
    required this.tasks,
    required this.diagnostics,
    required this.onRetry,
  });

  final List<ProcessingTask> tasks;
  final List<WorkflowRunDiagnostic> diagnostics;
  final ValueChanged<ProcessingTask> onRetry;

  @override
  Widget build(BuildContext context) {
    final visible = tasks.take(4).toList();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F1E9),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Symbols.low_priority, color: _sage, size: 20),
              SizedBox(width: 8),
              Text('最近任务', style: TextStyle(fontWeight: FontWeight.w900)),
            ],
          ),
          const SizedBox(height: 8),
          for (final task in visible)
            _RecentTaskTile(
              task: task,
              diagnostics: diagnostics,
              onRetry: onRetry,
            ),
        ],
      ),
    );
  }
}

class _RecentTaskTile extends StatelessWidget {
  const _RecentTaskTile({
    required this.task,
    required this.diagnostics,
    required this.onRetry,
  });

  final ProcessingTask task;
  final List<WorkflowRunDiagnostic> diagnostics;
  final ValueChanged<ProcessingTask> onRetry;

  @override
  Widget build(BuildContext context) {
    final details = processingTaskDetailLines(task, diagnostics);
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.56),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _line),
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 10),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        collapsedShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
        ),
        leading: Icon(
          taskStatusIcon(task.status),
          color: taskStatusColor(task.status),
          size: 20,
        ),
        title: Text(
          task.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Text(
          task.error == null
              ? taskStatusLabel(task.status)
              : '${taskStatusLabel(task.status)}：${task.error}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Color(0xFF667067), fontSize: 12),
        ),
        trailing: task.status == ProcessingTaskStatus.failed
            ? TextButton.icon(
                onPressed: () => onRetry(task),
                icon: const Icon(Symbols.refresh, size: 18),
                label: const Text('重试'),
              )
            : const Icon(Symbols.expand_more),
        children: [
          for (final line in details)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 72,
                    child: Text(
                      line.key,
                      style: const TextStyle(
                        color: Color(0xFF667067),
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      line.value,
                      style: TextStyle(
                        color: line.warning ? _rust : _ink,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _EditorView extends StatelessWidget {
  const _EditorView({
    required this.selected,
    required this.controller,
    required this.pendingAiReview,
    required this.preview,
    required this.onPreviewChanged,
    required this.onSave,
    required this.onCopy,
    required this.onShare,
    required this.onOpenLocation,
    required this.onOrganizeAi,
    required this.onOcrAllImages,
    required this.onOcrImage,
    required this.onConfirmPendingAi,
    required this.onCancelPendingWrite,
    required this.onDismissPendingAi,
    required this.appFlowyEditorKey,
    required this.onInsert,
    this.embedded = false,
  });

  final CaptureItem? selected;
  final TextEditingController controller;
  final PendingAiReview? pendingAiReview;
  final bool preview;
  final ValueChanged<bool> onPreviewChanged;
  final VoidCallback onSave;
  final VoidCallback onCopy;
  final VoidCallback onShare;
  final VoidCallback onOpenLocation;
  final VoidCallback onOrganizeAi;
  final VoidCallback onOcrAllImages;
  final ValueChanged<String> onOcrImage;
  final VoidCallback onConfirmPendingAi;
  final VoidCallback onCancelPendingWrite;
  final VoidCallback onDismissPendingAi;
  final GlobalKey<_AppFlowyMarkdownBodyEditorState> appFlowyEditorKey;
  final ValueChanged<MarkdownInsertCommand> onInsert;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final item = selected;
    final content = Card(
      margin: EdgeInsets.zero,
      shape: embedded
          ? const RoundedRectangleBorder()
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: const BorderSide(color: _line),
            ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 720;
          final title = Text(
            item?.title ?? '请从笔记列表中选择',
            maxLines: compact ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
          );
          final primaryActionStyle = FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            minimumSize: const Size(0, 34),
            textStyle: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          );
          final actions = Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.tonalIcon(
                style: primaryActionStyle,
                onPressed: item == null ? null : onOrganizeAi,
                icon: const Icon(Symbols.auto_awesome, size: 16),
                label: const Text('AI 整理'),
              ),
              FilledButton.icon(
                style: primaryActionStyle.copyWith(
                  backgroundColor: WidgetStateProperty.resolveWith(
                    (states) =>
                        states.contains(WidgetState.disabled) ? null : _sage,
                  ),
                ),
                onPressed: item == null ? null : onSave,
                icon: const Icon(Symbols.save, size: 16),
                label: const Text('保存'),
              ),
              _EditorMoreMenu(
                enabled: item != null,
                onSource: () => _showSourceMarkdownSheet(context),
                onCopy: onCopy,
                onShare: onShare,
                onOpenLocation: onOpenLocation,
                onOcrAllImages: onOcrAllImages,
              ),
            ],
          );
          final pageHeader = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  compact
                      ? _editorContentInsetCompact
                      : _editorContentInsetDesktop,
                  8,
                  compact
                      ? _editorContentInsetCompact
                      : _editorContentInsetDesktop,
                  6,
                ),
                child: compact
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [title, const SizedBox(height: 8), actions],
                      )
                    : Row(
                        children: [
                          Expanded(child: title),
                          const SizedBox(width: 10),
                          actions,
                        ],
                      ),
              ),
              if (item != null)
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: controller,
                  builder: (context, value, _) => _CompactNoteMetadataBar(
                    horizontalInset: compact
                        ? _editorContentInsetCompact
                        : _editorContentInsetDesktop,
                    metadata: noteMetadataFromMarkdown(
                      value.text,
                      fallback: item,
                    ),
                  ),
                ),
              _MarkdownToolbar(
                enabled: item != null,
                horizontalInset: compact
                    ? _editorContentInsetCompact
                    : _editorContentInsetDesktop,
                onInsert: _handleToolbarInsert,
                onOcrAllImages: onOcrAllImages,
              ),
              if (pendingAiReview != null)
                _PendingAiReviewBanner(
                  review: pendingAiReview!,
                  onConfirm: onConfirmPendingAi,
                  onCancelWrite: onCancelPendingWrite,
                  onDismiss: onDismissPendingAi,
                ),
              const Divider(height: 1),
            ],
          );

          if (item == null) {
            return const _EditorEmptyState();
          }

          return CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(child: pageHeader),
              SliverFillRemaining(
                hasScrollBody: false,
                child: _editorBody(
                  splitPreview: editorUsesSplitPreview(constraints.maxWidth),
                  shrinkWrap: true,
                  horizontalInset: compact
                      ? _editorContentInsetCompact
                      : _editorContentInsetDesktop,
                ),
              ),
            ],
          );
        },
      ),
    );

    if (embedded) return content;

    return Padding(
      key: const ValueKey('editor'),
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
      child: content,
    );
  }

  Widget _editorBody({
    required bool splitPreview,
    bool shrinkWrap = false,
    double horizontalInset = _editorContentInsetDesktop,
  }) {
    if (splitPreview) {
      return Row(
        children: [
          Expanded(
            child: _bodyEditor(
              shrinkWrap: shrinkWrap,
              horizontalInset: horizontalInset,
            ),
          ),
          const VerticalDivider(width: 1),
          Expanded(
            child: ValueListenableBuilder<TextEditingValue>(
              valueListenable: controller,
              builder: (context, value, _) => _markdownPreview(value.text),
            ),
          ),
        ],
      );
    }
    return _visualEditor(
      shrinkWrap: shrinkWrap,
      horizontalInset: horizontalInset,
    );
  }

  Widget _sourceEditor() {
    return TextField(
      controller: controller,
      expands: true,
      maxLines: null,
      minLines: null,
      keyboardType: TextInputType.multiline,
      style: const TextStyle(fontFamily: 'Menlo', fontSize: 14, height: 1.55),
      decoration: const InputDecoration(
        border: InputBorder.none,
        contentPadding: EdgeInsets.all(18),
      ),
    );
  }

  Widget _visualEditor({
    bool shrinkWrap = false,
    double horizontalInset = _editorContentInsetDesktop,
  }) {
    return _bodyEditor(
      shrinkWrap: shrinkWrap,
      horizontalInset: horizontalInset,
    );
  }

  Widget _bodyEditor({
    bool shrinkWrap = false,
    double horizontalInset = _editorContentInsetDesktop,
  }) {
    return AppFlowyMarkdownBodyEditor(
      key: appFlowyEditorKey,
      controller: controller,
      onOcrImage: onOcrImage,
      shrinkWrap: shrinkWrap,
      horizontalInset: horizontalInset,
    );
  }

  void _handleToolbarInsert(MarkdownInsertCommand command) {
    if (appFlowyEditorKey.currentState?.applyToolbarCommand(command) == true) {
      return;
    }
    onInsert(command);
  }

  Widget _markdownPreview(String markdown) {
    return Markdown(
      data: markdownPreviewDisplayBody(markdown),
      selectable: true,
      padding: const EdgeInsets.all(20),
      imageBuilder: (uri, title, alt) => _MarkdownImageActionSurface(
        imageUrl: uri.toString(),
        label: alt ?? title,
        onOcrImage: onOcrImage,
      ),
    );
  }

  void _showSourceMarkdownSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _paper2,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) {
        return SafeArea(
          top: false,
          child: SizedBox(
            height: MediaQuery.of(context).size.height * 0.76,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 12, 10),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Markdown 源码',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () {
                          Clipboard.setData(
                            ClipboardData(text: controller.text),
                          );
                          showMdAllToast(context, '源码已复制');
                        },
                        icon: const Icon(Symbols.content_copy, size: 18),
                        label: const Text('复制'),
                      ),
                      IconButton(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Symbols.close),
                        tooltip: '关闭',
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Expanded(child: _sourceEditor()),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
                  decoration: const BoxDecoration(
                    color: _paper,
                    border: Border(top: BorderSide(color: _line)),
                  ),
                  child: const Text(
                    '源码改动会立即同步到当前编辑器，点击保存后写入 Vault。',
                    style: TextStyle(color: Color(0xFF667067), fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

enum _EditorMenuAction { source, copy, share, openLocation, ocrAllImages }

class _EditorMoreMenu extends StatelessWidget {
  const _EditorMoreMenu({
    required this.enabled,
    required this.onSource,
    required this.onCopy,
    required this.onShare,
    required this.onOpenLocation,
    required this.onOcrAllImages,
  });

  final bool enabled;
  final VoidCallback onSource;
  final VoidCallback onCopy;
  final VoidCallback onShare;
  final VoidCallback onOpenLocation;
  final VoidCallback onOcrAllImages;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<_EditorMenuAction>(
      enabled: enabled,
      tooltip: '更多',
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 280),
      icon: const Icon(Symbols.more_horiz, size: 20),
      onSelected: (action) {
        switch (action) {
          case _EditorMenuAction.source:
            onSource();
            break;
          case _EditorMenuAction.copy:
            onCopy();
            break;
          case _EditorMenuAction.share:
            onShare();
            break;
          case _EditorMenuAction.openLocation:
            onOpenLocation();
            break;
          case _EditorMenuAction.ocrAllImages:
            onOcrAllImages();
            break;
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: _EditorMenuAction.source,
          child: ListTile(
            leading: Icon(Symbols.code),
            title: Text('查看/编辑源码'),
            dense: true,
          ),
        ),
        const PopupMenuItem(
          value: _EditorMenuAction.copy,
          child: ListTile(
            leading: Icon(Symbols.content_copy),
            title: Text('复制 Markdown'),
            dense: true,
          ),
        ),
        const PopupMenuItem(
          value: _EditorMenuAction.share,
          child: ListTile(
            leading: Icon(Symbols.ios_share),
            title: Text('分享'),
            dense: true,
          ),
        ),
        PopupMenuItem(
          value: _EditorMenuAction.openLocation,
          child: ListTile(
            leading: const Icon(Symbols.folder_open),
            title: Text(noteLocationActionLabel(isMacOS: Platform.isMacOS)),
            dense: true,
          ),
        ),
        const PopupMenuItem(
          value: _EditorMenuAction.ocrAllImages,
          child: ListTile(
            leading: Icon(Symbols.image_search),
            title: Text('识别全部图片'),
            dense: true,
          ),
        ),
      ],
    );
  }
}

class _PendingAiReviewBanner extends StatelessWidget {
  const _PendingAiReviewBanner({
    required this.review,
    required this.onConfirm,
    required this.onCancelWrite,
    required this.onDismiss,
  });

  final PendingAiReview review;
  final VoidCallback onConfirm;
  final VoidCallback onCancelWrite;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final ai = review.enhancement;
    final title = preferredAiTitle(ai.title, review.fallbackTitle);
    final tags = ai.tags.isEmpty ? review.fallbackTags : ai.tags;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      decoration: const BoxDecoration(
        color: Color(0xFFF7F5EE),
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Icon(Symbols.auto_awesome, color: _sage),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${aiEnhancementSourceLabel(ai.source)}整理结果待确认：$title',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
                Text(
                  [
                    aiEnhancementSourceLabel(ai.source),
                    if (ai.diagnostic.trim().isNotEmpty) ai.diagnostic.trim(),
                    if (ai.category.trim().isNotEmpty) ai.category.trim(),
                    if (tags.isNotEmpty) tags.take(4).join('、'),
                    if (ai.summary.trim().isNotEmpty) ai.summary.trim(),
                  ].join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF667067)),
                ),
              ],
            ),
          ),
          FilledButton.tonalIcon(
            onPressed: onConfirm,
            icon: const Icon(Symbols.done),
            label: const Text('确认并写入'),
          ),
          TextButton.icon(
            onPressed: onCancelWrite,
            icon: const Icon(Symbols.delete),
            label: const Text('取消写入'),
          ),
          TextButton.icon(
            onPressed: onDismiss,
            icon: const Icon(Symbols.close),
            label: const Text('跳过 AI'),
          ),
        ],
      ),
    );
  }
}

class _AiConfirmMetadataPanel extends StatelessWidget {
  const _AiConfirmMetadataPanel({
    required this.titleController,
    required this.categoryController,
    required this.tagsController,
    required this.summaryController,
  });

  final TextEditingController titleController;
  final TextEditingController categoryController;
  final TextEditingController tagsController;
  final TextEditingController summaryController;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: _paper2,
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            '文章信息',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          const Text(
            '确认元数据后保存至 Vault',
            style: TextStyle(color: Color(0xFF5C5C5C), fontSize: 12),
          ),
          const SizedBox(height: 18),
          const _PlatformBadgeRow(),
          const SizedBox(height: 18),
          TextField(
            controller: titleController,
            decoration: const InputDecoration(
              labelText: '标题',
              prefixIcon: Icon(Symbols.title),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: categoryController,
            decoration: const InputDecoration(
              labelText: '分类',
              prefixIcon: Icon(Symbols.category),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: tagsController,
            decoration: const InputDecoration(
              labelText: '标签',
              helperText: '用逗号、空格或顿号分隔',
              prefixIcon: Icon(Symbols.sell),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: summaryController,
            minLines: 7,
            maxLines: 12,
            decoration: const InputDecoration(
              alignLabelWithHint: true,
              labelText: '摘要',
              prefixIcon: Icon(Symbols.notes),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 18),
          const _ConfirmStatusPill(
            icon: Symbols.cloud_done,
            label: '附件状态',
            value: '已保存到 Vault / S3',
          ),
          const SizedBox(height: 8),
          const _ConfirmStatusPill(
            icon: Symbols.auto_awesome,
            label: 'AI 处理',
            value: '摘要生成完成',
          ),
        ],
      ),
    );
  }
}

class _AiConfirmPreviewPanel extends StatefulWidget {
  const _AiConfirmPreviewPanel({required this.title, required this.markdown});

  final String title;
  final String markdown;

  @override
  State<_AiConfirmPreviewPanel> createState() => _AiConfirmPreviewPanelState();
}

class _AiConfirmPreviewPanelState extends State<_AiConfirmPreviewPanel> {
  late final TextEditingController _searchController;
  bool _source = false;
  bool _matchesOnly = false;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim();
    final body = markdownPreviewDisplayBody(widget.markdown);
    final matchCount = countTextMatches(body, query);
    final visibleBody = _matchesOnly && query.isNotEmpty
        ? markdownBlocksMatchingQuery(body, query)
        : body;
    return Container(
      color: _paper,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: _line)),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  '读取到的完整正文',
                  style: TextStyle(fontWeight: FontWeight.w900),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 168),
                  child: SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('预览')),
                      ButtonSegment(value: true, label: Text('源码')),
                    ],
                    selected: {_source},
                    onSelectionChanged: (value) =>
                        setState(() => _source = value.first),
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 260),
                  child: TextField(
                    controller: _searchController,
                    onChanged: (_) => setState(() {}),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      isDense: true,
                      prefixIcon: const Icon(Symbols.search, size: 18),
                      suffixIcon: query.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '清空搜索',
                              icon: const Icon(Symbols.close, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _matchesOnly = false);
                              },
                            ),
                      labelText: '搜索正文',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
                _ConfirmStatusPill(
                  icon: Symbols.manage_search,
                  label: '匹配',
                  value: query.isEmpty ? '未搜索' : '$matchCount 处',
                ),
                FilterChip(
                  selected: _matchesOnly,
                  onSelected: query.isEmpty
                      ? null
                      : (value) => setState(() => _matchesOnly = value),
                  avatar: const Icon(Symbols.filter_alt, size: 16),
                  label: const Text('只看匹配段落'),
                  visualDensity: VisualDensity.compact,
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: body));
                    showMdAllToast(context, '读取正文已复制');
                  },
                  icon: const Icon(Symbols.content_copy, size: 18),
                  label: const Text('复制正文'),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 28),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _paper2,
                  border: Border.all(color: _line),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: _source
                    ? SingleChildScrollView(
                        padding: const EdgeInsets.all(22),
                        child: SelectableText(
                          visibleBody,
                          style: const TextStyle(
                            fontFamily: 'Menlo',
                            fontSize: 13,
                            height: 1.55,
                          ),
                        ),
                      )
                    : Markdown(
                        data: visibleBody,
                        selectable: true,
                        padding: const EdgeInsets.all(28),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlatformBadgeRow extends StatelessWidget {
  const _PlatformBadgeRow();

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: const [
        Chip(
          avatar: Icon(Symbols.inbox, size: 16, color: _sage),
          label: Text('收件箱'),
          visualDensity: VisualDensity.compact,
        ),
        Chip(
          avatar: Icon(Symbols.folder, size: 16, color: _sage),
          label: Text('Inbox / Clippings'),
          visualDensity: VisualDensity.compact,
        ),
      ],
    );
  }
}

class _ConfirmStatusPill extends StatelessWidget {
  const _ConfirmStatusPill({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _accentSoft,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: _sage),
          const SizedBox(width: 8),
          Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
          const Spacer(),
          Text(value, style: const TextStyle(color: _sage, fontSize: 12)),
        ],
      ),
    );
  }
}

class _CompactNoteMetadataBar extends StatelessWidget {
  const _CompactNoteMetadataBar({
    required this.metadata,
    required this.horizontalInset,
  });

  final NoteMetadata metadata;
  final double horizontalInset;

  @override
  Widget build(BuildContext context) {
    final images = imageAttachmentsFromList(metadata.attachments).length;
    final attachmentText = metadata.attachments.isEmpty
        ? '无附件'
        : '${metadata.attachments.length} 个附件${images > 0 ? ' · $images 张图片' : ''}';
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(horizontalInset, 5, horizontalInset, 5),
      decoration: const BoxDecoration(
        color: Color(0xFFF7F5EE),
        border: Border(top: BorderSide(color: _line)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _MetadataPill(
              icon: Symbols.public,
              label: platformDisplayName(metadata.platform),
            ),
            if (metadata.author.trim().isNotEmpty)
              _MetadataPill(icon: Symbols.person, label: metadata.author),
            if (metadata.createdAt != null)
              _MetadataPill(
                icon: Symbols.schedule,
                label: DateFormat(
                  'yyyy-MM-dd HH:mm',
                ).format(metadata.createdAt!),
              ),
            _MetadataPill(
              icon: Symbols.folder,
              label: metadata.folder.isEmpty ? 'Vault' : metadata.folder,
            ),
            _MetadataPill(icon: Symbols.attach_file, label: attachmentText),
            if (metadata.sourceUrl.trim().isNotEmpty)
              _MetadataPill(icon: Symbols.link, label: metadata.sourceUrl),
          ],
        ),
      ),
    );
  }
}

class _MetadataPill extends StatelessWidget {
  const _MetadataPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 5),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 260),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: _paper2,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: _sage),
            const SizedBox(width: 3),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF59615B),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _MarkdownImageAction { open, copyLink, ocr }

class _MarkdownImageActionSurface extends StatelessWidget {
  const _MarkdownImageActionSurface({
    required this.imageUrl,
    this.label,
    this.onOcrImage,
  });

  final String imageUrl;
  final String? label;
  final ValueChanged<String>? onOcrImage;

  @override
  Widget build(BuildContext context) {
    final cleanLabel = label?.trim();
    final image = _buildImage();
    final content = Tooltip(
      message: cleanLabel == null || cleanLabel.isEmpty ? '点击查看图片' : cleanLabel,
      child: Semantics(
        button: true,
        label: cleanLabel == null || cleanLabel.isEmpty
            ? '图片操作'
            : '图片操作：$cleanLabel',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _showImageViewer(context),
            onSecondaryTapDown: (details) =>
                _showImageMenu(context, details.globalPosition),
            onLongPressStart: (details) =>
                _showImageMenu(context, details.globalPosition),
            child: image,
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 360),
        child: content,
      ),
    );
  }

  Widget _buildImage({bool large = false}) {
    final radius = BorderRadius.circular(8);
    const fit = BoxFit.contain;
    final image = _imageWidget(fit: fit, fillWidth: !large);
    return ClipRRect(
      borderRadius: radius,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFFECE8DC),
          borderRadius: radius,
          border: Border.all(color: _line),
        ),
        child: Padding(padding: const EdgeInsets.all(2), child: image),
      ),
    );
  }

  Widget _imageWidget({required BoxFit fit, required bool fillWidth}) {
    final placeholder = _ImagePlaceholder(
      label: attachmentDisplayLabel(imageUrl),
    );
    if (isRemoteAttachmentLink(imageUrl)) {
      return Image.network(
        imageUrl,
        fit: fit,
        width: fillWidth ? double.infinity : null,
        errorBuilder: (_, _, _) => placeholder,
      );
    }
    final uri = Uri.tryParse(imageUrl);
    final path = uri != null && uri.scheme == 'file'
        ? uri.toFilePath()
        : imageUrl;
    final file = File(path);
    if (file.existsSync()) {
      return Image.file(
        file,
        fit: fit,
        width: fillWidth ? double.infinity : null,
        errorBuilder: (_, _, _) => placeholder,
      );
    }
    return placeholder;
  }

  Future<void> _showImageMenu(BuildContext context, Offset position) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final selected = await showMenu<_MarkdownImageAction>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(position.dx, position.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        const PopupMenuItem(
          value: _MarkdownImageAction.open,
          child: _ImageActionMenuRow(icon: Symbols.open_in_full, label: '放大查看'),
        ),
        const PopupMenuItem(
          value: _MarkdownImageAction.copyLink,
          child: _ImageActionMenuRow(icon: Symbols.link, label: '复制图片链接'),
        ),
        if (onOcrImage != null)
          const PopupMenuItem(
            value: _MarkdownImageAction.ocr,
            child: _ImageActionMenuRow(
              icon: Symbols.image_search,
              label: '识别文字',
            ),
          ),
      ],
    );
    if (selected == null || !context.mounted) return;
    switch (selected) {
      case _MarkdownImageAction.open:
        _showImageViewer(context);
      case _MarkdownImageAction.copyLink:
        await _copyImageLink(context);
      case _MarkdownImageAction.ocr:
        onOcrImage?.call(imageUrl);
    }
  }

  Future<void> _showImageViewer(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980, maxHeight: 760),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label?.trim().isNotEmpty == true
                            ? label!.trim()
                            : attachmentDisplayLabel(imageUrl),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      icon: const Icon(Symbols.close),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: Container(
                  color: const Color(0xFF111211),
                  child: InteractiveViewer(
                    minScale: 0.6,
                    maxScale: 5,
                    child: Center(child: _buildImage(large: true)),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _copyImageLink(dialogContext),
                      icon: const Icon(Symbols.link),
                      label: const Text('复制图片链接'),
                    ),
                    if (onOcrImage != null)
                      FilledButton.tonalIcon(
                        onPressed: () {
                          Navigator.of(dialogContext).pop();
                          onOcrImage?.call(imageUrl);
                        },
                        icon: const Icon(Symbols.image_search),
                        label: const Text('识别文字'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _copyImageLink(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: imageUrl));
    if (!context.mounted) return;
    showMdAllToast(context, '图片链接已复制');
  }
}

class _ImageActionMenuRow extends StatelessWidget {
  const _ImageActionMenuRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [Icon(icon, size: 20), const SizedBox(width: 10), Text(label)],
    );
  }
}

class _ImagePlaceholder extends StatelessWidget {
  const _ImagePlaceholder({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 72),
      padding: const EdgeInsets.all(10),
      color: const Color(0xFFECE8DC),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Symbols.broken_image, color: _sage),
            const SizedBox(height: 4),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFF59615B),
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AppFlowyMarkdownBodyEditor extends StatefulWidget {
  const AppFlowyMarkdownBodyEditor({
    super.key,
    required this.controller,
    required this.onOcrImage,
    this.shrinkWrap = false,
    this.horizontalInset = _editorContentInsetDesktop,
  });

  final TextEditingController controller;
  final ValueChanged<String> onOcrImage;
  final bool shrinkWrap;
  final double horizontalInset;

  @override
  State<AppFlowyMarkdownBodyEditor> createState() =>
      _AppFlowyMarkdownBodyEditorState();
}

class _AppFlowyMarkdownBodyEditorState
    extends State<AppFlowyMarkdownBodyEditor> {
  late af.EditorState _editorState;
  StreamSubscription<dynamic>? _transactionSubscription;
  String _lastBody = '';
  bool _syncingFromAppFlowy = false;
  bool _syncingFromController = false;

  @override
  void initState() {
    super.initState();
    _buildEditorState(markdownPreviewBody(widget.controller.text));
    widget.controller.addListener(_handleControllerChanged);
  }

  @override
  void didUpdateWidget(covariant AppFlowyMarkdownBodyEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleControllerChanged);
      widget.controller.addListener(_handleControllerChanged);
      _buildEditorState(markdownPreviewBody(widget.controller.text));
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleControllerChanged);
    _transactionSubscription?.cancel();
    super.dispose();
  }

  void _buildEditorState(String markdownBody) {
    _transactionSubscription?.cancel();
    _lastBody = markdownBody.trimRight();
    af.Document document;
    try {
      final compatibleBody = appFlowyMarkdownImportBody(_lastBody);
      document = af.markdownToDocument(
        compatibleBody.trim().isEmpty ? '\n' : compatibleBody,
      );
    } catch (_) {
      document = af.markdownToDocument(
        '```markdown\n${_lastBody.replaceAll('```', '\\`\\`\\`')}\n```',
      );
    }
    _editorState = af.EditorState(document: document);
    _transactionSubscription = _editorState.transactionStream.listen((_) {
      _syncControllerFromEditor();
    });
  }

  void _handleControllerChanged() {
    if (_syncingFromAppFlowy || _syncingFromController) return;
    final body = markdownPreviewBody(widget.controller.text).trimRight();
    if (body == _lastBody) return;
    _syncingFromController = true;
    setState(() => _buildEditorState(body));
    _syncingFromController = false;
  }

  void _syncControllerFromEditor() {
    if (_syncingFromController) return;
    final body = af.documentToMarkdown(_editorState.document).trimRight();
    if (body == _lastBody) return;
    _lastBody = body;
    final fullMarkdown = replaceMarkdownBody(widget.controller.text, body);
    _syncingFromAppFlowy = true;
    widget.controller.value = TextEditingValue(
      text: fullMarkdown,
      selection: TextSelection.collapsed(offset: fullMarkdown.length),
    );
    _syncingFromAppFlowy = false;
  }

  bool applyToolbarCommand(MarkdownInsertCommand command) {
    if (_applyInlineToolbarCommand(command)) return true;
    if (_applyBlockToolbarCommand(command)) return true;
    return false;
  }

  bool _applyInlineToolbarCommand(MarkdownInsertCommand command) {
    final attributes = appFlowyInlineAttributesForCommand(command);
    if (attributes == null) return false;
    final selection = _editorState.selection?.normalized;
    if (selection == null || selection.isCollapsed || !selection.isSingle) {
      return false;
    }
    final node = _editorState.getNodeAtPath(selection.start.path);
    if (node == null || node.delta == null || selection.length <= 0) {
      return false;
    }
    final transaction = _editorState.transaction
      ..formatText(node, selection.startIndex, selection.length, attributes);
    unawaited(_editorState.apply(transaction));
    return true;
  }

  bool _applyBlockToolbarCommand(MarkdownInsertCommand command) {
    final targetType = appFlowyBlockTypeForCommand(command);
    if (targetType == null) return false;
    final selection = _editorState.selection?.normalized;
    if (selection == null) return false;
    final node = _editorState.getNodeAtPath(selection.start.path);
    if (node == null || node.delta == null) return false;
    final selectedSameType =
        node.type == targetType &&
        (targetType != af.HeadingBlockKeys.type ||
            node.attributes[af.HeadingBlockKeys.level] == 2);
    unawaited(
      _editorState.formatNode(
        selection,
        (node) => node.copyWith(
          type: selectedSameType ? af.ParagraphBlockKeys.type : targetType,
          attributes: selectedSameType
              ? {
                  af.ParagraphBlockKeys.delta: (node.delta ?? af.Delta())
                      .toJson(),
                }
              : appFlowyBlockAttributesForCommand(command: command, node: node),
        ),
      ),
    );
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: _paper2,
      child: af.AppFlowyEditor(
        editorState: _editorState,
        autoFocus: false,
        shrinkWrap: widget.shrinkWrap,
        blockComponentBuilders: {
          ...af.standardBlockComponentBuilderMap,
          af.ImageBlockKeys.type: af.ImageBlockComponentBuilder(
            showMenu: true,
            menuBuilder: (node, state) {
              final imageUrl =
                  node.attributes[af.ImageBlockKeys.url]?.toString() ?? '';
              if (imageUrl.trim().isEmpty) return const SizedBox.shrink();
              return Positioned(
                right: 18,
                top: 18,
                child: _AppFlowyImageActionBar(
                  imageUrl: imageUrl,
                  onOcrImage: widget.onOcrImage,
                ),
              );
            },
          ),
        },
        editorStyle: af.EditorStyle.desktop(
          padding: EdgeInsets.symmetric(
            horizontal: widget.horizontalInset,
            vertical: 12,
          ),
          cursorColor: _sage,
          selectionColor: _sage.withValues(alpha: 0.18),
          textStyleConfiguration: const af.TextStyleConfiguration(
            lineHeight: 1.35,
            text: TextStyle(fontSize: 16, color: _ink, height: 1.35),
            bold: TextStyle(fontWeight: FontWeight.w800),
            code: TextStyle(
              fontFamily: 'Menlo',
              fontSize: 14,
              color: _ink,
              backgroundColor: Color(0xFFF2F0EA),
            ),
          ),
        ),
      ),
    );
  }
}

class _AppFlowyImageActionBar extends StatelessWidget {
  const _AppFlowyImageActionBar({
    required this.imageUrl,
    required this.onOcrImage,
  });

  final String imageUrl;
  final ValueChanged<String> onOcrImage;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _paper2.withValues(alpha: 0.94),
      elevation: 4,
      shadowColor: Colors.black.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _line),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _AppFlowyImageActionButton(
              tooltip: '放大查看',
              icon: Symbols.open_in_full,
              onPressed: () => _showImageViewer(context),
            ),
            _AppFlowyImageActionButton(
              tooltip: '复制图片链接',
              icon: Symbols.link,
              onPressed: () => _copyImageLink(context),
            ),
            _AppFlowyImageActionButton(
              tooltip: '识别文字',
              icon: Symbols.image_search,
              onPressed: () => onOcrImage(imageUrl),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showImageViewer(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 980, maxHeight: 760),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        attachmentDisplayLabel(imageUrl),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      icon: const Icon(Symbols.close),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: Container(
                  color: const Color(0xFF111211),
                  child: InteractiveViewer(
                    minScale: 0.6,
                    maxScale: 5,
                    child: Center(
                      child: _MarkdownImageActionSurface(
                        imageUrl: imageUrl,
                        onOcrImage: onOcrImage,
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _copyImageLink(dialogContext),
                      icon: const Icon(Symbols.link),
                      label: const Text('复制图片链接'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () {
                        Navigator.of(dialogContext).pop();
                        onOcrImage(imageUrl);
                      },
                      icon: const Icon(Symbols.image_search),
                      label: const Text('识别文字'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _copyImageLink(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: imageUrl));
    if (!context.mounted) return;
    showMdAllToast(context, '图片链接已复制');
  }
}

class _AppFlowyImageActionButton extends StatelessWidget {
  const _AppFlowyImageActionButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      iconSize: 20,
      constraints: const BoxConstraints.tightFor(width: 34, height: 34),
      padding: EdgeInsets.zero,
      onPressed: onPressed,
      icon: Icon(icon, color: _sage),
    );
  }
}

class BodyOnlyMarkdownEditor extends StatefulWidget {
  const BodyOnlyMarkdownEditor({
    super.key,
    required this.controller,
    required this.onOcrImage,
  });

  final TextEditingController controller;
  final ValueChanged<String> onOcrImage;

  @override
  State<BodyOnlyMarkdownEditor> createState() => _BodyOnlyMarkdownEditorState();
}

class _BodyOnlyMarkdownEditorState extends State<BodyOnlyMarkdownEditor> {
  late final TextEditingController _bodyController;
  final Map<int, TextEditingController> _blockControllers = {};
  bool _syncingFromParent = false;
  bool _syncingToParent = false;
  int? _editingBlockIndex;

  @override
  void initState() {
    super.initState();
    _bodyController = TextEditingController(
      text: markdownPreviewBody(widget.controller.text),
    );
    widget.controller.addListener(_syncFromParent);
    _bodyController.addListener(_syncToParent);
  }

  @override
  void didUpdateWidget(covariant BodyOnlyMarkdownEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_syncFromParent);
      widget.controller.addListener(_syncFromParent);
      _syncFromParent();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_syncFromParent);
    _bodyController.removeListener(_syncToParent);
    _bodyController.dispose();
    for (final controller in _blockControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _syncFromParent() {
    if (_syncingToParent) return;
    final nextBody = markdownPreviewBody(widget.controller.text);
    if (_bodyController.text == nextBody) return;
    final previousOffset = _bodyController.selection.baseOffset;
    final nextOffset = previousOffset < 0
        ? nextBody.length
        : math.min(previousOffset, nextBody.length);
    _syncingFromParent = true;
    _bodyController.value = TextEditingValue(
      text: nextBody,
      selection: TextSelection.collapsed(offset: nextOffset),
    );
    _editingBlockIndex = null;
    _disposeBlockControllers();
    _syncingFromParent = false;
  }

  void _syncToParent() {
    if (_syncingFromParent) return;
    _syncingToParent = true;
    final next = replaceMarkdownBody(
      widget.controller.text,
      _bodyController.text,
    );
    if (widget.controller.text != next) {
      widget.controller.text = next;
    }
    _syncingToParent = false;
  }

  @override
  Widget build(BuildContext context) {
    final blocks = parseMarkdownVisualBlocks(_bodyController.text);
    if (blocks.isEmpty) {
      return TextField(
        controller: _bodyController,
        expands: true,
        maxLines: null,
        minLines: null,
        keyboardType: TextInputType.multiline,
        style: const TextStyle(fontSize: 16, height: 1.62, color: _ink),
        decoration: const InputDecoration(
          border: InputBorder.none,
          contentPadding: EdgeInsets.all(20),
          filled: true,
          fillColor: _paper2,
          hintText: '直接编辑 Markdown 正文，视觉模式会按块渲染。',
        ),
      );
    }
    return ColoredBox(
      color: _paper2,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 28),
        itemCount: blocks.length + 1,
        itemBuilder: (context, index) {
          if (index == blocks.length) {
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: OutlinedButton.icon(
                onPressed: _appendParagraph,
                icon: const Icon(Symbols.add),
                label: const Text('添加段落'),
              ),
            );
          }
          final block = blocks[index];
          final editing = _editingBlockIndex == index;
          return _MarkdownVisualBlockEditor(
            key: ValueKey('visual-block-$index-${block.start}-${block.end}'),
            block: block,
            editing: editing,
            controller: _controllerForBlock(index, block.markdown),
            onOcrImage: widget.onOcrImage,
            onTap: () => setState(() => _editingBlockIndex = index),
            onChanged: (value) => _replaceBlock(block, value),
            onSubmitted: () => setState(() => _editingBlockIndex = null),
          );
        },
      ),
    );
  }

  TextEditingController _controllerForBlock(int index, String markdown) {
    final controller = _blockControllers.putIfAbsent(
      index,
      () => MarkdownInlineEditingController(text: markdown),
    );
    if (controller.text != markdown && _editingBlockIndex != index) {
      controller.text = markdown;
    }
    return controller;
  }

  void _replaceBlock(MarkdownVisualBlock block, String markdown) {
    final current = _bodyController.text;
    final currentBlocks = parseMarkdownVisualBlocks(current);
    final editingIndex = _editingBlockIndex;
    final activeBlock =
        editingIndex != null && editingIndex < currentBlocks.length
        ? currentBlocks[editingIndex]
        : block;
    final safeStart = activeBlock.start.clamp(0, current.length).toInt();
    final safeEnd = activeBlock.end.clamp(safeStart, current.length).toInt();
    final next = current.replaceRange(safeStart, safeEnd, markdown);
    if (next == current) return;
    _bodyController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(
        offset: math.min(safeStart + markdown.length, next.length),
      ),
    );
  }

  void _appendParagraph() {
    final current = _bodyController.text.trimRight();
    _bodyController.text = current.isEmpty ? '新段落' : '$current\n\n新段落';
    _editingBlockIndex =
        parseMarkdownVisualBlocks(_bodyController.text).length - 1;
    _disposeBlockControllers();
    setState(() {});
  }

  void _disposeBlockControllers() {
    for (final controller in _blockControllers.values) {
      controller.dispose();
    }
    _blockControllers.clear();
  }
}

class _MarkdownVisualBlockEditor extends StatefulWidget {
  const _MarkdownVisualBlockEditor({
    super.key,
    required this.block,
    required this.editing,
    required this.controller,
    required this.onOcrImage,
    required this.onTap,
    required this.onChanged,
    required this.onSubmitted,
  });

  final MarkdownVisualBlock block;
  final bool editing;
  final TextEditingController controller;
  final ValueChanged<String> onOcrImage;
  final VoidCallback onTap;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;

  @override
  State<_MarkdownVisualBlockEditor> createState() =>
      _MarkdownVisualBlockEditorState();
}

class _MarkdownVisualBlockEditorState
    extends State<_MarkdownVisualBlockEditor> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: widget.editing ? const Color(0xFFFFFEFA) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: widget.editing ? _sage : Colors.transparent,
          ),
        ),
        child: widget.editing ? _editor() : _preview(),
      ),
    );
  }

  Widget _editor() {
    if (widget.block.kind == MarkdownVisualBlockKind.table) {
      return Padding(padding: const EdgeInsets.all(10), child: _renderBlock());
    }
    if (widget.block.kind == MarkdownVisualBlockKind.heading) {
      final heading =
          parseMarkdownHeading(widget.block.markdown) ??
          MarkdownHeadingModel(
            level: widget.block.headingLevel.clamp(1, 6),
            text: '',
          );
      return Padding(
        padding: const EdgeInsets.all(10),
        child: _MarkdownHeadingEditor(
          heading: heading,
          onChanged: widget.onChanged,
        ),
      );
    }
    if (widget.block.kind == MarkdownVisualBlockKind.quote) {
      final quote =
          parseMarkdownQuote(widget.block.markdown) ??
          const MarkdownQuoteModel(text: '');
      return Padding(
        padding: const EdgeInsets.all(10),
        child: _MarkdownQuoteEditor(quote: quote, onChanged: widget.onChanged),
      );
    }
    if (widget.block.kind == MarkdownVisualBlockKind.code) {
      final code =
          parseMarkdownCodeBlock(widget.block.markdown) ??
          const MarkdownCodeBlockModel(language: '', code: '');
      return Padding(
        padding: const EdgeInsets.all(10),
        child: _MarkdownCodeBlockEditor(
          codeBlock: code,
          onChanged: widget.onChanged,
        ),
      );
    }
    if (widget.block.kind == MarkdownVisualBlockKind.list) {
      final list = parseMarkdownList(widget.block.markdown);
      if (list != null &&
          parseMarkdownTaskList(widget.block.markdown) == null) {
        return Padding(
          padding: const EdgeInsets.all(10),
          child: _MarkdownListEditor(list: list, onChanged: widget.onChanged),
        );
      }
    }
    if (widget.block.kind == MarkdownVisualBlockKind.image) {
      final image = parseMarkdownImage(widget.block.markdown);
      if (image != null) {
        return Padding(
          padding: const EdgeInsets.all(10),
          child: _MarkdownImageEditor(
            image: image,
            onChanged: widget.onChanged,
            onOcrImage: widget.onOcrImage,
          ),
        );
      }
    }
    if (widget.block.kind == MarkdownVisualBlockKind.horizontalRule) {
      return Padding(
        padding: const EdgeInsets.all(10),
        child: _MarkdownHorizontalRuleEditor(onChanged: widget.onChanged),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(10),
      child: TextField(
        controller: widget.controller,
        autofocus: true,
        minLines: 1,
        maxLines: null,
        keyboardType: TextInputType.multiline,
        onChanged: widget.onChanged,
        onEditingComplete: widget.onSubmitted,
        style: genericEditorTextStyle(widget.block.kind),
        decoration: const InputDecoration(
          border: InputBorder.none,
          isDense: true,
          hintText: '编辑这个 Markdown 块',
        ),
      ),
    );
  }

  Widget _preview() {
    return InkWell(
      onTap: widget.onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: SizedBox(
                width: 24,
                child: AnimatedOpacity(
                  duration: const Duration(milliseconds: 120),
                  opacity: _hovered ? 1 : 0,
                  child: Icon(
                    _blockIcon(widget.block.kind),
                    size: 18,
                    color: _sage,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(child: _renderBlock()),
          ],
        ),
      ),
    );
  }

  Widget _renderBlock() {
    final markdown = widget.block.markdown.trimRight();
    if (widget.block.kind == MarkdownVisualBlockKind.heading) {
      final text = markdown.replaceFirst(RegExp(r'^#{1,6}\s*'), '');
      return Text(
        text.isEmpty ? '标题' : text,
        style: TextStyle(
          fontSize: widget.block.headingLevel <= 1
              ? 26
              : widget.block.headingLevel == 2
              ? 22
              : 18,
          fontWeight: FontWeight.w900,
          color: _ink,
          height: 1.24,
        ),
      );
    }
    if (widget.block.kind == MarkdownVisualBlockKind.code) {
      final code = parseMarkdownCodeBlock(markdown);
      final language = code?.language.trim() ?? '';
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFF202124),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (language.isNotEmpty) ...[
              Text(
                language,
                style: const TextStyle(
                  color: Color(0xFFB7C2B7),
                  fontFamily: 'Menlo',
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              code?.code ??
                  markdown.replaceAll(RegExp(r'^```[^\n]*\n?|\n?```$'), ''),
              style: const TextStyle(
                color: Color(0xFFEDE9DF),
                fontFamily: 'Menlo',
                height: 1.45,
              ),
            ),
          ],
        ),
      );
    }
    if (widget.block.kind == MarkdownVisualBlockKind.quote) {
      final quote = parseMarkdownQuote(markdown);
      if (quote != null) {
        return _MarkdownQuotePreview(quote: quote);
      }
    }
    if (widget.block.kind == MarkdownVisualBlockKind.horizontalRule) {
      return const _MarkdownHorizontalRulePreview();
    }
    if (widget.block.kind == MarkdownVisualBlockKind.image) {
      final image = parseMarkdownImage(markdown);
      if (image != null) {
        return _MarkdownImageActionSurface(
          imageUrl: image.url,
          label: image.alt.isEmpty ? null : image.alt,
          onOcrImage: widget.onOcrImage,
        );
      }
      return MarkdownBody(data: markdown, selectable: false);
    }
    if (widget.block.kind == MarkdownVisualBlockKind.table) {
      final table = parseMarkdownTable(markdown);
      if (table != null) {
        return widget.editing
            ? _MarkdownTableCellEditor(
                table: table,
                onChanged: widget.onChanged,
              )
            : _MarkdownTablePreview(table: table);
      }
    }
    if (widget.block.kind == MarkdownVisualBlockKind.list) {
      final taskItems = parseMarkdownTaskList(markdown);
      if (taskItems != null) {
        return _MarkdownTaskListPreview(
          items: taskItems,
          onToggle: (index) =>
              widget.onChanged(toggleMarkdownTaskListItem(markdown, index)),
        );
      }
      final list = parseMarkdownList(markdown);
      if (list != null) {
        return _MarkdownListPreview(list: list);
      }
    }
    return MarkdownBody(data: markdown, selectable: false);
  }
}

class _MarkdownTaskListPreview extends StatelessWidget {
  const _MarkdownTaskListPreview({required this.items, required this.onToggle});

  final List<MarkdownTaskListItem> items;
  final ValueChanged<int> onToggle;

  @override
  Widget build(BuildContext context) {
    final baseStyle = DefaultTextStyle.of(
      context,
    ).style.copyWith(color: _ink, fontSize: 15, height: 1.38);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < items.length; index += 1)
          Padding(
            padding: EdgeInsets.only(bottom: index == items.length - 1 ? 0 : 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 30,
                  height: 30,
                  child: Checkbox(
                    value: items[index].checked,
                    onChanged: (_) => onToggle(index),
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 5),
                    child: RichText(
                      text: buildMarkdownInlineTextSpan(
                        items[index].text,
                        items[index].checked
                            ? baseStyle.copyWith(
                                color: const Color(0xFF667067),
                                decoration: TextDecoration.lineThrough,
                              )
                            : baseStyle,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _MarkdownListPreview extends StatelessWidget {
  const _MarkdownListPreview({required this.list});

  final MarkdownListModel list;

  @override
  Widget build(BuildContext context) {
    final style = DefaultTextStyle.of(
      context,
    ).style.copyWith(color: _ink, fontSize: 15, height: 1.42);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var index = 0; index < list.items.length; index += 1)
          Padding(
            padding: EdgeInsets.only(
              bottom: index == list.items.length - 1 ? 0 : 6,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 28,
                  child: Text(
                    list.ordered ? '${index + 1}.' : '•',
                    textAlign: TextAlign.right,
                    style: style.copyWith(
                      color: _sage,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: RichText(
                    text: buildMarkdownInlineTextSpan(list.items[index], style),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _MarkdownListEditor extends StatefulWidget {
  const _MarkdownListEditor({required this.list, required this.onChanged});

  final MarkdownListModel list;
  final ValueChanged<String> onChanged;

  @override
  State<_MarkdownListEditor> createState() => _MarkdownListEditorState();
}

class _MarkdownListEditorState extends State<_MarkdownListEditor> {
  late bool _ordered;
  late List<TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    _ordered = widget.list.ordered;
    _controllers = _createControllers(widget.list.items);
  }

  @override
  void didUpdateWidget(covariant _MarkdownListEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.list.ordered != widget.list.ordered) {
      _ordered = widget.list.ordered;
    }
    if (oldWidget.list.items.join('\u0000') !=
        widget.list.items.join('\u0000')) {
      _disposeControllers();
      _controllers = _createControllers(widget.list.items);
    }
  }

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ChoiceChip(
              label: const Text('项目符号'),
              selected: !_ordered,
              onSelected: (_) => _setOrdered(false),
              visualDensity: VisualDensity.compact,
            ),
            ChoiceChip(
              label: const Text('编号'),
              selected: _ordered,
              onSelected: (_) => _setOrdered(true),
              visualDensity: VisualDensity.compact,
            ),
            TextButton.icon(
              onPressed: _addItem,
              icon: const Icon(Symbols.add, size: 18),
              label: const Text('添加项'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (var index = 0; index < _controllers.length; index += 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              children: [
                SizedBox(
                  width: 32,
                  child: Text(
                    _ordered ? '${index + 1}.' : '•',
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      color: _sage,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _controllers[index],
                    autofocus: index == 0,
                    minLines: 1,
                    maxLines: null,
                    onChanged: (_) => _emit(),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: OutlineInputBorder(),
                      hintText: '列表项',
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: '删除项',
                  onPressed: _controllers.length <= 1
                      ? null
                      : () => _removeItem(index),
                  icon: const Icon(Symbols.remove_circle_outline),
                ),
              ],
            ),
          ),
      ],
    );
  }

  List<TextEditingController> _createControllers(List<String> items) {
    final source = items.isEmpty ? ['列表项'] : items;
    return source.map((item) => TextEditingController(text: item)).toList();
  }

  void _setOrdered(bool ordered) {
    setState(() => _ordered = ordered);
    _emit();
  }

  void _addItem() {
    setState(() => _controllers.add(TextEditingController(text: '新列表项')));
    _emit();
  }

  void _removeItem(int index) {
    final controller = _controllers.removeAt(index);
    controller.dispose();
    setState(() {});
    _emit();
  }

  void _emit() {
    widget.onChanged(
      MarkdownListModel(
        ordered: _ordered,
        items: _controllers.map((controller) => controller.text).toList(),
      ).toMarkdown(),
    );
  }

  void _disposeControllers() {
    for (final controller in _controllers) {
      controller.dispose();
    }
  }
}

class _MarkdownHeadingEditor extends StatefulWidget {
  const _MarkdownHeadingEditor({
    required this.heading,
    required this.onChanged,
  });

  final MarkdownHeadingModel heading;
  final ValueChanged<String> onChanged;

  @override
  State<_MarkdownHeadingEditor> createState() => _MarkdownHeadingEditorState();
}

class _MarkdownHeadingEditorState extends State<_MarkdownHeadingEditor> {
  late final TextEditingController _controller;
  late int _level;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.heading.text);
    _level = widget.heading.level.clamp(1, 6).toInt();
  }

  @override
  void didUpdateWidget(covariant _MarkdownHeadingEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.heading.text != widget.heading.text &&
        _controller.text != widget.heading.text) {
      _controller.text = widget.heading.text;
    }
    if (oldWidget.heading.level != widget.heading.level) {
      _level = widget.heading.level.clamp(1, 6).toInt();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final level in const [1, 2, 3, 4])
              ChoiceChip(
                label: Text('H$level'),
                selected: _level == level,
                onSelected: (_) => _setLevel(level),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _controller,
          autofocus: true,
          onChanged: (_) => _emit(),
          style: TextStyle(
            fontSize: _level <= 1
                ? 26
                : _level == 2
                ? 22
                : 18,
            height: 1.24,
            fontWeight: FontWeight.w900,
            color: _ink,
          ),
          decoration: const InputDecoration(
            border: InputBorder.none,
            isDense: true,
            hintText: '标题',
          ),
        ),
      ],
    );
  }

  void _setLevel(int level) {
    setState(() => _level = level);
    _emit();
  }

  void _emit() {
    widget.onChanged(
      MarkdownHeadingModel(level: _level, text: _controller.text).toMarkdown(),
    );
  }
}

class _MarkdownQuotePreview extends StatelessWidget {
  const _MarkdownQuotePreview({required this.quote});

  final MarkdownQuoteModel quote;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 10, 12, 10),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF4ED),
        border: const Border(left: BorderSide(color: _sage, width: 4)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: RichText(
        text: buildMarkdownInlineTextSpan(
          quote.text.isEmpty ? '引用' : quote.text,
          const TextStyle(
            color: Color(0xFF3F4B42),
            fontSize: 15,
            height: 1.48,
            fontStyle: FontStyle.italic,
          ),
        ),
      ),
    );
  }
}

class _MarkdownQuoteEditor extends StatefulWidget {
  const _MarkdownQuoteEditor({required this.quote, required this.onChanged});

  final MarkdownQuoteModel quote;
  final ValueChanged<String> onChanged;

  @override
  State<_MarkdownQuoteEditor> createState() => _MarkdownQuoteEditorState();
}

class _MarkdownQuoteEditorState extends State<_MarkdownQuoteEditor> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.quote.text);
  }

  @override
  void didUpdateWidget(covariant _MarkdownQuoteEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.quote.text != widget.quote.text &&
        _controller.text != widget.quote.text) {
      _controller.text = widget.quote.text;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFEFF4ED),
        borderRadius: BorderRadius.circular(8),
        border: const Border(left: BorderSide(color: _sage, width: 4)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: TextField(
        controller: _controller,
        autofocus: true,
        minLines: 1,
        maxLines: null,
        keyboardType: TextInputType.multiline,
        onChanged: (_) => _emit(),
        style: const TextStyle(
          color: Color(0xFF3F4B42),
          fontSize: 15,
          height: 1.48,
          fontStyle: FontStyle.italic,
        ),
        decoration: const InputDecoration(
          border: InputBorder.none,
          isDense: true,
          hintText: '引用内容',
        ),
      ),
    );
  }

  void _emit() {
    widget.onChanged(MarkdownQuoteModel(text: _controller.text).toMarkdown());
  }
}

class _MarkdownCodeBlockEditor extends StatefulWidget {
  const _MarkdownCodeBlockEditor({
    required this.codeBlock,
    required this.onChanged,
  });

  final MarkdownCodeBlockModel codeBlock;
  final ValueChanged<String> onChanged;

  @override
  State<_MarkdownCodeBlockEditor> createState() =>
      _MarkdownCodeBlockEditorState();
}

class _MarkdownCodeBlockEditorState extends State<_MarkdownCodeBlockEditor> {
  late final TextEditingController _languageController;
  late final TextEditingController _codeController;

  @override
  void initState() {
    super.initState();
    _languageController = TextEditingController(
      text: widget.codeBlock.language,
    );
    _codeController = TextEditingController(text: widget.codeBlock.code);
  }

  @override
  void didUpdateWidget(covariant _MarkdownCodeBlockEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.codeBlock.language != widget.codeBlock.language &&
        _languageController.text != widget.codeBlock.language) {
      _languageController.text = widget.codeBlock.language;
    }
    if (oldWidget.codeBlock.code != widget.codeBlock.code &&
        _codeController.text != widget.codeBlock.code) {
      _codeController.text = widget.codeBlock.code;
    }
  }

  @override
  void dispose() {
    _languageController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF202124),
        borderRadius: BorderRadius.circular(8),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 180,
            child: TextField(
              controller: _languageController,
              onChanged: (_) => _emit(),
              style: const TextStyle(
                color: Color(0xFFEDE9DF),
                fontFamily: 'Menlo',
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
              decoration: const InputDecoration(
                isDense: true,
                border: OutlineInputBorder(),
                labelText: '语言',
                hintText: 'dart',
                labelStyle: TextStyle(color: Color(0xFFB7C2B7)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _codeController,
            autofocus: true,
            minLines: 3,
            maxLines: null,
            keyboardType: TextInputType.multiline,
            onChanged: (_) => _emit(),
            style: const TextStyle(
              color: Color(0xFFEDE9DF),
              fontFamily: 'Menlo',
              fontSize: 14,
              height: 1.45,
            ),
            decoration: const InputDecoration(
              border: InputBorder.none,
              isDense: true,
              hintText: '代码',
              hintStyle: TextStyle(color: Color(0xFF9AA39A)),
            ),
          ),
        ],
      ),
    );
  }

  void _emit() {
    widget.onChanged(
      MarkdownCodeBlockModel(
        language: _languageController.text,
        code: _codeController.text,
      ).toMarkdown(),
    );
  }
}

class _MarkdownImageEditor extends StatefulWidget {
  const _MarkdownImageEditor({
    required this.image,
    required this.onChanged,
    required this.onOcrImage,
  });

  final MarkdownImageModel image;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onOcrImage;

  @override
  State<_MarkdownImageEditor> createState() => _MarkdownImageEditorState();
}

class _MarkdownImageEditorState extends State<_MarkdownImageEditor> {
  late final TextEditingController _altController;
  late final TextEditingController _urlController;

  @override
  void initState() {
    super.initState();
    _altController = TextEditingController(text: widget.image.alt);
    _urlController = TextEditingController(text: widget.image.url);
  }

  @override
  void didUpdateWidget(covariant _MarkdownImageEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image.alt != widget.image.alt &&
        _altController.text != widget.image.alt) {
      _altController.text = widget.image.alt;
    }
    if (oldWidget.image.url != widget.image.url &&
        _urlController.text != widget.image.url) {
      _urlController.text = widget.image.url;
    }
  }

  @override
  void dispose() {
    _altController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final imageUrl = _urlController.text.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (imageUrl.isNotEmpty) ...[
          _MarkdownImageActionSurface(
            imageUrl: imageUrl,
            label: _altController.text.trim().isEmpty
                ? null
                : _altController.text.trim(),
            onOcrImage: widget.onOcrImage,
          ),
          const SizedBox(height: 10),
        ],
        TextField(
          controller: _altController,
          onChanged: (_) => _emit(),
          decoration: const InputDecoration(
            labelText: '图片说明',
            hintText: '可选',
            prefixIcon: Icon(Symbols.notes),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _urlController,
          onChanged: (_) => _emit(),
          decoration: const InputDecoration(
            labelText: '图片链接',
            hintText: 'https://... 或 Vault 相对路径',
            prefixIcon: Icon(Symbols.link),
          ),
        ),
      ],
    );
  }

  void _emit() {
    widget.onChanged(
      MarkdownImageModel(
        alt: _altController.text,
        url: _urlController.text,
      ).toMarkdown(),
    );
  }
}

class _MarkdownHorizontalRulePreview extends StatelessWidget {
  const _MarkdownHorizontalRulePreview();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 10),
      child: Divider(height: 1, thickness: 1.4, color: _line),
    );
  }
}

class _MarkdownHorizontalRuleEditor extends StatelessWidget {
  const _MarkdownHorizontalRuleEditor({required this.onChanged});

  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F1E9),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _line),
      ),
      child: Row(
        children: [
          const Expanded(child: _MarkdownHorizontalRulePreview()),
          const SizedBox(width: 12),
          OutlinedButton.icon(
            onPressed: () => onChanged('---'),
            icon: const Icon(Symbols.horizontal_rule),
            label: const Text('分割线'),
          ),
        ],
      ),
    );
  }
}

class _MarkdownTablePreview extends StatelessWidget {
  const _MarkdownTablePreview({required this.table});

  final MarkdownTableModel table;

  @override
  Widget build(BuildContext context) {
    final columns = table.columnCount;
    final rows = normalizedMarkdownTableRows(table);
    if (columns == 0 || rows.isEmpty) {
      return const Text('空表格', style: TextStyle(color: Color(0xFF667067)));
    }
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Table(
        defaultColumnWidth: const IntrinsicColumnWidth(),
        border: TableBorder.all(color: _line),
        children: [
          for (var rowIndex = 0; rowIndex < rows.length; rowIndex += 1)
            TableRow(
              decoration: BoxDecoration(
                color: rowIndex == 0
                    ? const Color(0xFFECE8DC)
                    : Colors.transparent,
              ),
              children: [
                for (final cell in rows[rowIndex])
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    child: Text(
                      cell,
                      style: TextStyle(
                        fontWeight: rowIndex == 0
                            ? FontWeight.w900
                            : FontWeight.w500,
                        color: _ink,
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _MarkdownTableCellEditor extends StatefulWidget {
  const _MarkdownTableCellEditor({
    required this.table,
    required this.onChanged,
  });

  final MarkdownTableModel table;
  final ValueChanged<String> onChanged;

  @override
  State<_MarkdownTableCellEditor> createState() =>
      _MarkdownTableCellEditorState();
}

class _MarkdownTableCellEditorState extends State<_MarkdownTableCellEditor> {
  late List<List<TextEditingController>> _controllers;

  @override
  void initState() {
    super.initState();
    _controllers = _createControllers(widget.table);
  }

  @override
  void didUpdateWidget(covariant _MarkdownTableCellEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.table.rows != widget.table.rows) {
      _disposeControllers();
      _controllers = _createControllers(widget.table);
    }
  }

  @override
  void dispose() {
    _disposeControllers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _controllers;
    if (rows.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              TextButton.icon(
                onPressed: _addRow,
                icon: const Icon(Symbols.add, size: 18),
                label: const Text('新增行'),
              ),
              TextButton.icon(
                onPressed: _addColumn,
                icon: const Icon(Symbols.view_column_2, size: 18),
                label: const Text('新增列'),
              ),
              TextButton.icon(
                onPressed: rows.length <= 1 ? null : _removeLastRow,
                icon: const Icon(Symbols.remove, size: 18),
                label: const Text('删除末行'),
              ),
              TextButton.icon(
                onPressed: rows.first.length <= 1 ? null : _removeLastColumn,
                icon: const Icon(Symbols.view_column_2, size: 18),
                label: const Text('删除末列'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (var rowIndex = 0; rowIndex < rows.length; rowIndex += 1)
            Row(
              children: [
                for (
                  var columnIndex = 0;
                  columnIndex < rows[rowIndex].length;
                  columnIndex += 1
                )
                  Container(
                    width: 150,
                    margin: const EdgeInsets.only(right: 6, bottom: 6),
                    child: TextField(
                      controller: rows[rowIndex][columnIndex],
                      onChanged: (_) => _emitMarkdown(),
                      style: TextStyle(
                        fontWeight: rowIndex == 0
                            ? FontWeight.w800
                            : FontWeight.w500,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        labelText: rowIndex == 0
                            ? '表头 ${columnIndex + 1}'
                            : 'R$rowIndex C${columnIndex + 1}',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  List<List<TextEditingController>> _createControllers(
    MarkdownTableModel table,
  ) {
    return normalizedMarkdownTableRows(table)
        .map(
          (row) =>
              row.map((cell) => TextEditingController(text: cell)).toList(),
        )
        .toList();
  }

  void _emitMarkdown() {
    final rows = _controllers
        .map((row) => row.map((controller) => controller.text).toList())
        .toList();
    widget.onChanged(markdownTableToMarkdown(MarkdownTableModel(rows: rows)));
  }

  void _replaceTable(MarkdownTableModel table) {
    _disposeControllers();
    _controllers = _createControllers(table);
    setState(() {});
    _emitMarkdown();
  }

  MarkdownTableModel _currentTable() {
    return MarkdownTableModel(
      rows: _controllers
          .map((row) => row.map((controller) => controller.text).toList())
          .toList(),
    );
  }

  void _addRow() => _replaceTable(markdownTableAddRow(_currentTable()));

  void _addColumn() => _replaceTable(markdownTableAddColumn(_currentTable()));

  void _removeLastRow() =>
      _replaceTable(markdownTableRemoveLastRow(_currentTable()));

  void _removeLastColumn() =>
      _replaceTable(markdownTableRemoveLastColumn(_currentTable()));

  void _disposeControllers() {
    for (final row in _controllers) {
      for (final controller in row) {
        controller.dispose();
      }
    }
  }
}

IconData _blockIcon(MarkdownVisualBlockKind kind) {
  return switch (kind) {
    MarkdownVisualBlockKind.heading => Symbols.title,
    MarkdownVisualBlockKind.paragraph => Symbols.notes,
    MarkdownVisualBlockKind.list => Symbols.format_list_bulleted,
    MarkdownVisualBlockKind.quote => Symbols.format_quote,
    MarkdownVisualBlockKind.code => Symbols.code_blocks,
    MarkdownVisualBlockKind.table => Symbols.table,
    MarkdownVisualBlockKind.image => Symbols.image,
    MarkdownVisualBlockKind.horizontalRule => Symbols.horizontal_rule,
  };
}

TextStyle genericEditorTextStyle(MarkdownVisualBlockKind kind) {
  if (kind == MarkdownVisualBlockKind.paragraph) {
    return const TextStyle(fontSize: 15, height: 1.58, color: _ink);
  }
  return const TextStyle(fontFamily: 'Menlo', fontSize: 14, height: 1.5);
}

class _EditorEmptyState extends StatelessWidget {
  const _EditorEmptyState();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: const [
              Icon(Symbols.note_stack, size: 42, color: _sage),
              SizedBox(height: 12),
              Text(
                '请从笔记列表中选择',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MarkdownToolbar extends StatelessWidget {
  const _MarkdownToolbar({
    required this.enabled,
    required this.horizontalInset,
    required this.onInsert,
    required this.onOcrAllImages,
  });

  final bool enabled;
  final double horizontalInset;
  final ValueChanged<MarkdownInsertCommand> onInsert;
  final VoidCallback onOcrAllImages;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: horizontalInset, vertical: 4),
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: AbsorbPointer(
          absorbing: !enabled,
          child: Row(
            children: [
              _Tool(
                icon: Symbols.data_object,
                label: '元数据',
                onTap: () => onInsert(frontmatterInsertCommand()),
              ),
              _Tool(
                icon: Symbols.title,
                label: '这是标题',
                onTap: () => onInsert(
                  const MarkdownInsertCommand(
                    before: '## ',
                    after: '',
                    placeholder: '标题',
                    selectionStartOffset: 3,
                    selectionEndOffset: 5,
                  ),
                ),
              ),
              _Tool(
                icon: Symbols.subject,
                label: '这是正文',
                onTap: () => onInsert(
                  const MarkdownInsertCommand(
                    before: '',
                    after: '',
                    placeholder: '正文',
                  ),
                ),
              ),
              _Tool(
                icon: Symbols.format_bold,
                label: '加粗',
                onTap: () => onInsert(
                  const MarkdownInsertCommand(
                    before: '**',
                    after: '**',
                    selectionStartOffset: 2,
                  ),
                ),
              ),
              _Tool(
                icon: Symbols.format_italic,
                label: '斜体',
                onTap: () => onInsert(
                  const MarkdownInsertCommand(
                    before: '*',
                    after: '*',
                    selectionStartOffset: 1,
                  ),
                ),
              ),
              _Tool(
                icon: Symbols.format_list_bulleted,
                label: '列表',
                onTap: () => onInsert(
                  const MarkdownInsertCommand(
                    before: '- ',
                    after: '',
                    placeholder: '列表项',
                    selectionStartOffset: 2,
                    selectionEndOffset: 5,
                  ),
                ),
              ),
              _Tool(
                icon: Symbols.checklist,
                label: '待办',
                onTap: () => onInsert(
                  const MarkdownInsertCommand(
                    before: '- [ ] ',
                    after: '',
                    placeholder: '待办',
                    selectionStartOffset: 6,
                    selectionEndOffset: 8,
                  ),
                ),
              ),
              _Tool(
                icon: Symbols.format_quote,
                label: '引用',
                onTap: () => onInsert(
                  const MarkdownInsertCommand(
                    before: '> ',
                    after: '',
                    placeholder: '引用',
                    selectionStartOffset: 2,
                    selectionEndOffset: 4,
                  ),
                ),
              ),
              _Tool(
                icon: Symbols.add_link,
                label: '链接',
                onTap: () => onInsert(
                  const MarkdownInsertCommand(
                    before: '[',
                    after: '](https://)',
                    placeholder: '文字',
                    selectionStartOffset: 1,
                    selectionEndOffset: 3,
                  ),
                ),
              ),
              _Tool(
                icon: Symbols.image,
                label: '图片',
                onTap: () => onInsert(
                  const MarkdownInsertCommand(
                    before: '![说明](',
                    after: ')',
                    placeholder: 'https://',
                    selectionStartOffset: 6,
                    selectionEndOffset: 14,
                  ),
                ),
              ),
              _Tool(
                icon: Symbols.image_search,
                label: '识别全部图片',
                onTap: onOcrAllImages,
              ),
              _Tool(
                icon: Symbols.code_blocks,
                label: '代码块',
                onTap: () => onInsert(
                  const MarkdownInsertCommand(
                    before: '```\n',
                    after: '\n```',
                    selectionStartOffset: 4,
                  ),
                ),
              ),
              _Tool(
                icon: Symbols.table,
                label: '表格',
                onTap: () => onInsert(
                  const MarkdownInsertCommand(
                    before: '\n| 列 A | 列 B |\n|---|---|\n|  |  |\n',
                    after: '',
                    selectionStartOffset: 27,
                    selectionEndOffset: 27,
                  ),
                ),
              ),
              _Tool(
                icon: Symbols.horizontal_rule,
                label: '分割线',
                onTap: () => onInsert(
                  const MarkdownInsertCommand(
                    before: '\n---\n',
                    after: '',
                    selectionStartOffset: 5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tool extends StatelessWidget {
  const _Tool({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: Tooltip(
        message: label,
        waitDuration: const Duration(milliseconds: 350),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            hoverColor: _ink.withValues(alpha: 0.08),
            splashColor: _sage.withValues(alpha: 0.12),
            highlightColor: _ink.withValues(alpha: 0.06),
            onTap: onTap,
            child: SizedBox.square(
              dimension: 34,
              child: Center(child: Icon(icon, size: 18, color: _ink2)),
            ),
          ),
        ),
      ),
    );
  }
}

class _ApiStudioView extends StatefulWidget {
  const _ApiStudioView({
    required this.templates,
    required this.savedWorkflows,
    required this.creatorSessions,
    required this.onTestTemplate,
    required this.onTestWorkflowDraft,
    required this.onInferWorkflowDraft,
    required this.onSaveDraft,
    required this.onUpdateWorkflowDraft,
    required this.onSaveCreatorSession,
    required this.onDeleteCreatorSession,
    required this.onWorkflowEnabledChanged,
    required this.onWorkflowPriorityChanged,
    required this.onWorkflowDuplicate,
    required this.onWorkflowDelete,
    required this.diagnostics,
    required this.debugAdvice,
    required this.debugAdviceKey,
    required this.debugging,
    required this.onDebugDiagnostics,
    required this.initialCreatorType,
    required this.creatorRequestId,
  });

  final List<ApiTemplate> templates;
  final List<SavedWorkflow> savedWorkflows;
  final List<WorkflowCreatorSession> creatorSessions;
  final Future<ApiTestResult> Function(ApiTemplate template, String url)
  onTestTemplate;
  final Future<ApiTestResult> Function(ApiWorkflowDraft draft, String input)
  onTestWorkflowDraft;
  final Future<ApiWorkflowDraft> Function({
    required String name,
    required String endpoint,
    required String source,
    ApiWorkflowDraft? baseDraft,
  })
  onInferWorkflowDraft;
  final Future<void> Function(ApiWorkflowDraft draft) onSaveDraft;
  final Future<void> Function(SavedWorkflow workflow, ApiWorkflowDraft draft)
  onUpdateWorkflowDraft;
  final Future<void> Function(WorkflowCreatorSession session)
  onSaveCreatorSession;
  final Future<void> Function(String id) onDeleteCreatorSession;
  final Future<void> Function(SavedWorkflow workflow, bool enabled)
  onWorkflowEnabledChanged;
  final Future<void> Function(SavedWorkflow workflow, int delta)
  onWorkflowPriorityChanged;
  final Future<void> Function(SavedWorkflow workflow) onWorkflowDuplicate;
  final Future<void> Function(SavedWorkflow workflow) onWorkflowDelete;
  final List<WorkflowRunDiagnostic> diagnostics;
  final String? debugAdvice;
  final String? debugAdviceKey;
  final bool debugging;
  final void Function(WorkflowRunDiagnostic? diagnostic) onDebugDiagnostics;
  final String? initialCreatorType;
  final int creatorRequestId;

  @override
  State<_ApiStudioView> createState() => _ApiStudioViewState();
}

enum _ApiStudioSection { home, workflows, logs }

class _ApiStudioViewState extends State<_ApiStudioView> {
  static const int _workflowLogPageSize = 30;

  final _workflowNameController = TextEditingController(text: '自定义剪藏 API');
  final _workflowEndpointController = TextEditingController();
  final _workflowSampleController = TextEditingController();
  final _workflowTestInputController = TextEditingController();
  final _draftMethodController = TextEditingController();
  final _draftEndpointController = TextEditingController();
  final _draftSuccessRuleController = TextEditingController();
  final _draftHeadersController = TextEditingController();
  final _draftQueryController = TextEditingController();
  final _draftBodyController = TextEditingController();
  final _draftTimeoutController = TextEditingController();
  final _draftRetryController = TextEditingController();
  final _draftInputKindsController = TextEditingController();
  final _workflowLogScrollController = ScrollController();
  final Map<String, TextEditingController> _fieldControllers = {};
  ApiWorkflowDraft? _draft;
  ApiTestResult? _draftTestResult;
  String? _draftError;
  bool _inferringDraft = false;
  bool _testingDraft = false;
  bool _draftDirtySinceTest = false;
  bool _requestDesignerExpanded = false;
  bool _workflowBuilderOpen = false;
  int _workflowCreationStep = 0;
  bool _editingPresetWorkflow = false;
  int _visibleLogCount = _workflowLogPageSize;
  _ApiStudioSection _studioSection = _ApiStudioSection.home;
  WorkflowRunDiagnostic? _selectedDiagnostic;
  SavedWorkflow? _editingWorkflow;
  String _workflowCreatorType = 'link_capture';
  final List<_WorkflowCreatorMessage> _workflowCreatorMessages = [];
  final List<String> _bodyTemplateOrder = [
    ...workflowBodyTemplateDefaultFields,
  ];
  final Set<String> _bodyTemplateSelected = {'content'};
  final Map<String, String> _bodyTemplateRenderModes = {};
  final Map<String, String> _parameterRoles = {};
  final Map<String, TextEditingController> _parameterOptionControllers = {};
  final Map<String, String> _responseRoles = {};
  int _handledCreatorRequestId = -1;
  String? _creatorSessionId;

  @override
  void initState() {
    super.initState();
    _workflowLogScrollController.addListener(_handleWorkflowLogScroll);
    _openRequestedCreatorAfterBuild();
  }

  @override
  void didUpdateWidget(covariant _ApiStudioView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.diagnostics.contains(_selectedDiagnostic)) {
      _selectedDiagnostic = null;
    }
    if (oldWidget.creatorRequestId != widget.creatorRequestId ||
        oldWidget.initialCreatorType != widget.initialCreatorType) {
      _openRequestedCreatorAfterBuild();
    }
  }

  @override
  void dispose() {
    _workflowNameController.dispose();
    _workflowEndpointController.dispose();
    _workflowSampleController.dispose();
    _workflowTestInputController.dispose();
    _draftMethodController.dispose();
    _draftEndpointController.dispose();
    _draftSuccessRuleController.dispose();
    _draftHeadersController.dispose();
    _draftQueryController.dispose();
    _draftBodyController.dispose();
    _draftTimeoutController.dispose();
    _draftRetryController.dispose();
    _draftInputKindsController.dispose();
    for (final controller in _fieldControllers.values) {
      controller.dispose();
    }
    for (final controller in _parameterOptionControllers.values) {
      controller.dispose();
    }
    _workflowLogScrollController
      ..removeListener(_handleWorkflowLogScroll)
      ..dispose();
    super.dispose();
  }

  void _handleWorkflowLogScroll() {
    if (_studioSection != _ApiStudioSection.logs) return;
    if (!_workflowLogScrollController.hasClients) return;
    final position = _workflowLogScrollController.position;
    if (position.extentAfter > 360) return;
    if (_visibleLogCount >= widget.diagnostics.length) return;
    setState(_loadMoreWorkflowLogs);
  }

  void _loadMoreWorkflowLogs() {
    _visibleLogCount = math.min(
      _visibleLogCount + _workflowLogPageSize,
      widget.diagnostics.length,
    );
  }

  void _refreshWorkflowLogs() {
    setState(() {
      _visibleLogCount = math.min(
        _workflowLogPageSize,
        widget.diagnostics.length,
      );
      _selectedDiagnostic = null;
    });
    showMdAllToast(context, '工作流日志已刷新');
  }

  void _openRequestedCreatorAfterBuild() {
    final type = widget.initialCreatorType;
    if (type == null || type.trim().isEmpty) return;
    if (_handledCreatorRequestId == widget.creatorRequestId) return;
    _handledCreatorRequestId = widget.creatorRequestId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _openWorkflowCreator(type);
    });
  }

  Future<void> _inferDraft() async {
    final sample = _workflowSampleController.text.trim();
    if (sample.isEmpty) {
      setState(() {
        _draftError = _draft == null
            ? '请先填写 API 使用说明，或粘贴 API 文档、curl、Swagger 片段、返回 JSON'
            : '请告诉 AI 这次要怎么修改，例如“改成 POST”“data.text 是正文”“图片放在正文最后”';
      });
      return;
    }
    final currentDraft = _editedDraft() ?? _draft;
    final refiningDraft = currentDraft != null;
    final name = _workflowNameController.text.trim().isEmpty
        ? workflowCreatorDefaultName(_workflowCreatorType)
        : _workflowNameController.text.trim();
    final source = refiningDraft
        ? workflowCreatorRevisionPrompt(
            type: _workflowCreatorType,
            request: sample,
            currentDraft: currentDraft,
          )
        : workflowCreatorPrompt(
            type: _workflowCreatorType,
            instructions: sample,
          );
    try {
      setState(() {
        _inferringDraft = true;
        _draftError = null;
        _creatorSessionId ??= const Uuid().v4();
        _workflowCreatorMessages.add(
          _WorkflowCreatorMessage(
            isUser: true,
            text:
                '${workflowCreatorTypeLabel(_workflowCreatorType)} · ${name.trim()}\n${sample.length > 180 ? '${sample.substring(0, 180)}...' : sample}',
          ),
        );
      });
      await _persistCreatorSession();
      final draft = await widget.onInferWorkflowDraft(
        name: name,
        endpoint: refiningDraft
            ? currentDraft.endpoint
            : _workflowEndpointController.text.trim(),
        source: source,
        baseDraft: refiningDraft ? currentDraft : null,
      );
      if (!mounted) return;
      final typedDraft = draft.copyWith(
        name: draft.name.trim().isEmpty ? name : draft.name,
        primaryType: _workflowCreatorType,
        inputKinds: workflowCreatorInputKinds(_workflowCreatorType),
        parameterRoles: {
          ...inferWorkflowParameterRoles(draft),
          ...draft.parameterRoles,
        },
        responseRoles: {
          ...inferWorkflowResponseRoles(draft.fields),
          ...draft.responseRoles,
        },
        enabled: false,
        testPassed: false,
      );
      setState(() {
        _draft = typedDraft;
        _draftError = null;
        _draftDirtySinceTest = false;
        _requestDesignerExpanded = true;
        _workflowCreationStep = refiningDraft ? _workflowCreationStep : 3;
        _workflowBuilderOpen = true;
        _workflowCreatorMessages.add(
          _WorkflowCreatorMessage(
            isUser: false,
            text: refiningDraft
                ? '已根据你的说明更新草稿。请继续确认当前步骤，或再告诉我还要怎么改。'
                : '已生成工作流草稿。请确认请求配置、字段映射和正文模板，然后用真实输入测试。',
          ),
        );
        _workflowSampleController.clear();
      });
      _loadDraftIntoEditors(typedDraft);
      await _persistCreatorSession();
    } catch (error) {
      setState(() {
        _draft = null;
        _draftError = '识别失败：$error';
        _workflowCreatorMessages.add(
          _WorkflowCreatorMessage(isUser: false, text: '生成失败：$error'),
        );
      });
      await _persistCreatorSession();
    } finally {
      if (mounted) {
        setState(() => _inferringDraft = false);
      }
    }
  }

  Future<void> _copyDraft() async {
    final draft = _editedDraft();
    if (draft == null) return;
    await Clipboard.setData(ClipboardData(text: draft.prettyJson()));
    if (!mounted) return;
    showMdAllToast(context, '工作流配置已复制');
  }

  Future<void> _importCurlIntoDraft() async {
    final current = _editedDraft() ?? _draft;
    if (current == null) return;
    final controller = TextEditingController();
    final curl = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('导入 cURL'),
          content: SizedBox(
            width: 640,
            child: TextField(
              controller: controller,
              minLines: 8,
              maxLines: 14,
              autofocus: true,
              decoration: const InputDecoration(
                alignLabelWithHint: true,
                labelText: '粘贴 cURL 命令',
                hintText:
                    'curl -X POST https://api.example.com/extract -H "Authorization: Bearer xxx" -d \'{"url":"{url}"}\'',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(controller.text),
              child: const Text('导入'),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (curl == null || curl.trim().isEmpty) return;
    final next = mergeCurlIntoWorkflowDraft(current, curl);
    setState(() {
      _draft = next;
      _requestDesignerExpanded = true;
      _markDraftDirty();
    });
    _loadDraftIntoEditors(next);
    if (!mounted) return;
    showMdAllToast(context, '已从 cURL 填充请求配置');
  }

  Future<void> _testDraft() async {
    final draft = _editedDraft();
    if (draft == null) return;
    final runtimeChoices = await showWorkflowRuntimeChoiceDialog(
      context,
      draft,
      title: '${draft.name} 测试参数',
      description: '测试当前配置前，请选择本次测试要发送的参数。取消后不会发送测试请求。',
      confirmLabel: '开始测试',
    );
    if (runtimeChoices == null) {
      if (!mounted) return;
      showMdAllToast(context, '已取消测试，没有发送 API 请求');
      return;
    }
    final requestDraft = applyWorkflowRuntimeChoices(draft, runtimeChoices);
    setState(() {
      _testingDraft = true;
      _draftTestResult = null;
    });
    final result = await widget.onTestWorkflowDraft(
      requestDraft,
      _workflowTestInputController.text,
    );
    if (!mounted) return;
    setState(() {
      _testingDraft = false;
      _draftTestResult = result;
      _draft = draft.copyWith(testPassed: result.ok, enabled: result.ok);
      _draftDirtySinceTest = false;
    });
  }

  Future<void> _saveEditedDraft() async {
    final draft = _editedDraft();
    if (draft == null) return;
    final canEnable = workflowDraftCanEnable(
      draft: draft,
      testResult: _draftTestResult,
      dirtySinceTest: _draftDirtySinceTest,
    );
    final savedDraft = draft.copyWith(
      enabled: canEnable,
      testPassed: canEnable,
    );
    final editingWorkflow = _editingWorkflow;
    if (editingWorkflow != null) {
      await widget.onUpdateWorkflowDraft(editingWorkflow, savedDraft);
    } else {
      await widget.onSaveDraft(savedDraft);
    }
    final sessionId = _creatorSessionId;
    if (!_editingPresetWorkflow &&
        editingWorkflow == null &&
        sessionId != null) {
      await widget.onDeleteCreatorSession(sessionId);
      _creatorSessionId = null;
    }
    if (!mounted) return;
    showMdAllToast(
      context,
      _editingPresetWorkflow
          ? (canEnable ? '预设已另存为用户工作流并启用' : '预设已另存为草稿，测试通过后才能启用')
          : editingWorkflow != null
          ? (canEnable ? '工作流已更新并启用' : '工作流已更新为草稿，测试通过后才能启用')
          : (canEnable ? '测试通过，工作流已保存并启用' : '已保存为草稿，测试通过后才能启用'),
    );
    setState(() {
      _workflowBuilderOpen = false;
      _editingWorkflow = null;
      _editingPresetWorkflow = false;
      _workflowCreationStep = 0;
      _studioSection = _ApiStudioSection.workflows;
    });
  }

  void _applySuggestedFields(Map<String, String> fields) {
    if (fields.isEmpty) return;
    setState(() {
      for (final entry in fields.entries) {
        _fieldControllers
                .putIfAbsent(entry.key, () => TextEditingController())
                .text =
            entry.value;
      }
      final draft = _editedDraft();
      if (draft != null) {
        _draft = draft;
      }
      _markDraftDirty();
    });
    showMdAllToast(context, '已应用识别到的字段映射');
  }

  void _loadTemplateAsDraft(ApiTemplate template) {
    final draft = apiTemplateWorkflowDraft(template);
    setState(() {
      _workflowNameController.text = draft.name;
      _workflowEndpointController.text = draft.endpoint;
      _draft = draft;
      _requestDesignerExpanded = true;
      _workflowCreationStep = 3;
      _workflowBuilderOpen = true;
      _editingWorkflow = null;
      _editingPresetWorkflow = true;
      _workflowTestInputController.clear();
      _draftDirtySinceTest = true;
    });
    _loadDraftIntoEditors(draft);
    showMdAllToast(context, '已载入预设，可编辑后另存为用户工作流');
  }

  void _openWorkflowCreator([String type = 'link_capture']) {
    setState(() {
      _workflowBuilderOpen = true;
      _creatorSessionId = const Uuid().v4();
      _editingWorkflow = null;
      _editingPresetWorkflow = false;
      _workflowCreatorType = type;
      _workflowNameController.text = workflowCreatorDefaultName(type);
      _workflowEndpointController.clear();
      _workflowSampleController.clear();
      _workflowTestInputController.clear();
      _draft = null;
      _draftTestResult = null;
      _draftError = null;
      _draftDirtySinceTest = false;
      _requestDesignerExpanded = false;
      _workflowCreationStep = 0;
      _workflowCreatorMessages
        ..clear()
        ..add(
          _WorkflowCreatorMessage(
            isUser: false,
            text: workflowCreatorInitialMessage(type),
          ),
        );
    });
  }

  void _openWorkflowEditor(SavedWorkflow workflow) {
    setState(() {
      _workflowBuilderOpen = true;
      _creatorSessionId = null;
      _editingWorkflow = workflow;
      _editingPresetWorkflow = false;
      _workflowNameController.text = workflow.draft.name;
      _workflowEndpointController.text = workflow.draft.endpoint;
      _workflowSampleController.clear();
      _workflowTestInputController.clear();
      _draft = workflow.draft;
      _draftTestResult = null;
      _draftError = null;
      _draftDirtySinceTest = false;
      _requestDesignerExpanded = false;
      _workflowCreationStep = 0;
      _workflowCreatorMessages
        ..clear()
        ..add(
          const _WorkflowCreatorMessage(
            isUser: false,
            text: '正在编辑已保存工作流。修改会影响之后新生成的笔记，不会改写已有笔记。',
          ),
        );
    });
    _loadDraftIntoEditors(workflow.draft);
  }

  void _backToWorkflowDashboard() {
    unawaited(_persistCreatorSession());
    setState(() {
      _workflowBuilderOpen = false;
      _editingWorkflow = null;
      _editingPresetWorkflow = false;
      _draftDirtySinceTest = false;
      _workflowCreationStep = 0;
      _studioSection = _ApiStudioSection.home;
    });
  }

  WorkflowCreatorSession? _currentCreatorSession() {
    if (_editingWorkflow != null || _editingPresetWorkflow) return null;
    final id = _creatorSessionId;
    if (id == null) return null;
    final instructions = _workflowSampleController.text.trim();
    final hasUserContent =
        instructions.isNotEmpty ||
        _draft != null ||
        _workflowCreatorMessages.any((message) => message.isUser);
    if (!hasUserContent) return null;
    return WorkflowCreatorSession(
      id: id,
      type: _workflowCreatorType,
      name: _workflowNameController.text.trim(),
      instructions: instructions,
      messages: [
        for (final message in _workflowCreatorMessages)
          WorkflowCreatorSessionMessage(
            isUser: message.isUser,
            text: message.text,
          ),
      ],
      draft: _editedDraft() ?? _draft,
      testInput: _workflowTestInputController.text,
      updatedAt: DateTime.now(),
    );
  }

  Future<void> _persistCreatorSession() async {
    final session = _currentCreatorSession();
    if (session == null) return;
    await widget.onSaveCreatorSession(session);
  }

  void _resumeCreatorSession(WorkflowCreatorSession session) {
    setState(() {
      _workflowBuilderOpen = true;
      _editingWorkflow = null;
      _editingPresetWorkflow = false;
      _creatorSessionId = session.id;
      _workflowCreatorType = session.type;
      _workflowNameController.text = session.name.trim().isEmpty
          ? workflowCreatorDefaultName(session.type)
          : session.name;
      _workflowEndpointController.text = session.draft?.endpoint ?? '';
      _workflowSampleController.text = session.instructions;
      _workflowTestInputController.text = session.testInput;
      _draft = session.draft;
      _draftTestResult = null;
      _draftError = null;
      _draftDirtySinceTest = false;
      _requestDesignerExpanded = session.draft != null;
      _workflowCreationStep = 0;
      _workflowCreatorMessages
        ..clear()
        ..addAll(
          session.messages.isEmpty
              ? [
                  _WorkflowCreatorMessage(
                    isUser: false,
                    text: workflowCreatorInitialMessage(session.type),
                  ),
                ]
              : session.messages.map(
                  (message) => _WorkflowCreatorMessage(
                    isUser: message.isUser,
                    text: message.text,
                  ),
                ),
        );
    });
    final draft = session.draft;
    if (draft != null) _loadDraftIntoEditors(draft);
  }

  void _markDraftDirty() {
    _draftDirtySinceTest = true;
    _draftTestResult = null;
    if (_draft != null) {
      _draft = _draft!.copyWith(testPassed: false, enabled: false);
    }
  }

  ApiWorkflowDraft? _editedDraft() {
    final draft = _draft;
    if (draft == null) return null;
    final fields = <String, String>{};
    for (final entry in _fieldControllers.entries) {
      final value = entry.value.text.trim();
      if (value.isNotEmpty) fields[entry.key] = value;
    }
    final workflowName = _workflowNameController.text.trim();
    final inputKinds = parseWorkflowInputKinds(_draftInputKindsController.text);
    return draft.copyWith(
      name: workflowName.isEmpty ? draft.name : workflowName,
      method: normalizedWorkflowMethod(_draftMethodController.text),
      endpoint: _draftEndpointController.text.trim(),
      successRule: _draftSuccessRuleController.text.trim(),
      notes: upsertWorkflowBodyTemplateNotes(
        notes: draft.notes,
        fields: _bodyTemplateOrder
            .where(_bodyTemplateSelected.contains)
            .toList(growable: false),
        source: workflowBodyTemplateSource(draft.notes) == 'ai'
            ? 'ai'
            : 'manual',
        renderModes: _bodyTemplateRenderModes,
      ),
      headers: parseWorkflowHeaders(_draftHeadersController.text),
      queryParams: parseWorkflowQueryParams(_draftQueryController.text),
      bodyTemplate: _draftBodyController.text.trim(),
      timeoutSeconds: _intInRange(
        _draftTimeoutController.text,
        fallback: draft.timeoutSeconds,
        min: 3,
        max: 120,
      ),
      retryCount: _intInRange(
        _draftRetryController.text,
        fallback: draft.retryCount,
        min: 0,
        max: 5,
      ),
      inputKinds: inputKinds,
      fields: fields,
      primaryType: workflowCreatorTypes.contains(_workflowCreatorType)
          ? _workflowCreatorType
          : workflowCreatorTypeFromInputKinds(inputKinds),
      parameterRoles: _currentParameterRoles(),
      parameterOptions: _currentParameterOptions(),
      responseRoles: _currentResponseRoles(fields),
    );
  }

  Map<String, String> _currentParameterRoles() {
    final params = workflowRequestParameters(
      (_draft ??
              const ApiWorkflowDraft(
                name: '',
                method: 'GET',
                endpoint: '',
                successRule: '',
                fields: {},
                notes: '',
              ))
          .copyWith(
            headers: parseWorkflowHeaders(_draftHeadersController.text),
            queryParams: parseWorkflowQueryParams(_draftQueryController.text),
            bodyTemplate: _draftBodyController.text.trim(),
          ),
    );
    return params.map(
      (key, value) => MapEntry(
        key,
        _parameterRoles[key] ?? inferWorkflowParameterRole(key, value),
      ),
    );
  }

  Map<String, List<String>> _currentParameterOptions() {
    final roles = _currentParameterRoles();
    final result = <String, List<String>>{};
    for (final entry in roles.entries) {
      if (entry.value != 'runtime_choice') continue;
      final options = _parameterOptionControllers[entry.key]?.text
          .split(RegExp(r'[,，\n]'))
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toSet()
          .toList();
      if (options != null && options.isNotEmpty) {
        result[entry.key] = options;
      }
    }
    return result;
  }

  Map<String, String> _currentResponseRoles(Map<String, String> fields) {
    return fields.map(
      (key, _) =>
          MapEntry(key, _responseRoles[key] ?? inferWorkflowResponseRole(key)),
    );
  }

  void _updateWorkflowParameterValue(String key, String value) {
    final cleanValue = value.trim();
    if (key.startsWith('headers.')) {
      final name = key.substring('headers.'.length);
      final headers = parseWorkflowHeaders(_draftHeadersController.text);
      headers[name] = cleanValue;
      _draftHeadersController.text = workflowHeadersText(headers);
      return;
    }
    if (key.startsWith('query.')) {
      final name = key.substring('query.'.length);
      final query = parseWorkflowQueryParams(_draftQueryController.text);
      query[name] = cleanValue;
      _draftQueryController.text = workflowQueryText(query);
      return;
    }
    if (key.startsWith('body.')) {
      final name = key.substring('body.'.length);
      _draftBodyController.text = updateWorkflowBodyParameterText(
        bodyTemplate: _draftBodyController.text,
        name: name,
        value: cleanValue,
      );
    }
  }

  Future<void> _addWorkflowParameter(String scope) async {
    final nameController = TextEditingController();
    final valueController = TextEditingController();
    final result = await showDialog<({String name, String value})>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('新增${workflowParameterScopeLabel(scope)}参数'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameController,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '参数名',
                  hintText: 'Authorization / url / type',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: valueController,
                decoration: const InputDecoration(
                  labelText: '参数值',
                  hintText: '{url} / Bearer xxx / fixed_value',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop((
              name: nameController.text.trim(),
              value: valueController.text.trim(),
            )),
            child: const Text('新增'),
          ),
        ],
      ),
    );
    nameController.dispose();
    valueController.dispose();
    if (result == null || result.name.isEmpty) return;
    setState(() {
      if (scope == 'headers') {
        final headers = parseWorkflowHeaders(_draftHeadersController.text);
        headers[result.name] = result.value;
        _draftHeadersController.text = workflowHeadersText(headers);
      } else if (scope == 'query') {
        final query = parseWorkflowQueryParams(_draftQueryController.text);
        query[result.name] = result.value;
        _draftQueryController.text = workflowQueryText(query);
      } else {
        _draftBodyController.text = updateWorkflowBodyParameterText(
          bodyTemplate: _draftBodyController.text,
          name: result.name,
          value: result.value,
        );
      }
      _markDraftDirty();
    });
  }

  void _deleteWorkflowParameter(String key) {
    setState(() {
      if (key.startsWith('headers.')) {
        final headers = parseWorkflowHeaders(_draftHeadersController.text);
        headers.remove(key.substring('headers.'.length));
        _draftHeadersController.text = workflowHeadersText(headers);
      } else if (key.startsWith('query.')) {
        final query = parseWorkflowQueryParams(_draftQueryController.text);
        query.remove(key.substring('query.'.length));
        _draftQueryController.text = workflowQueryText(query);
      } else if (key.startsWith('body.')) {
        final bodyKey = key.substring('body.'.length);
        _draftBodyController.text = removeWorkflowBodyParameterText(
          bodyTemplate: _draftBodyController.text,
          name: bodyKey,
        );
      }
      _parameterRoles.remove(key);
      _parameterOptionControllers.remove(key)?.dispose();
      _markDraftDirty();
    });
  }

  Future<void> _addWorkflowResponseField() async {
    final keyController = TextEditingController();
    final pathController = TextEditingController();
    var role = 'content';
    final result = await showDialog<({String key, String path, String role})>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('新增返回字段'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: keyController,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: '字段名',
                    hintText: 'content / cover / custom_field',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: pathController,
                  decoration: const InputDecoration(
                    labelText: 'JSONPath / 字段路径',
                    hintText: 'data.content / result.images[]',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  decoration: const InputDecoration(labelText: '返回含义'),
                  items: [
                    for (final item in workflowResponseRoleLabels.entries)
                      DropdownMenuItem(
                        value: item.key,
                        child: Text(item.value),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setDialogState(() => role = value);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop((
                key: keyController.text.trim(),
                path: pathController.text.trim(),
                role: role,
              )),
              child: const Text('新增'),
            ),
          ],
        ),
      ),
    );
    keyController.dispose();
    pathController.dispose();
    if (result == null || result.key.isEmpty || result.path.isEmpty) return;
    setState(() {
      _fieldControllers
              .putIfAbsent(result.key, () => TextEditingController())
              .text =
          result.path;
      _responseRoles[result.key] = result.role;
      if (!_bodyTemplateOrder.contains(result.key)) {
        _bodyTemplateOrder.add(result.key);
      }
      if (const {
        'content',
        'markdown',
        'images',
        'videos',
        'audios',
        'attachments',
        'transcript',
        'tables',
      }.contains(result.role)) {
        _bodyTemplateSelected.add(result.key);
      }
      _markDraftDirty();
    });
  }

  void _deleteWorkflowResponseField(String key) {
    setState(() {
      _fieldControllers.remove(key)?.dispose();
      _responseRoles.remove(key);
      _bodyTemplateSelected.remove(key);
      _bodyTemplateOrder.remove(key);
      _bodyTemplateRenderModes.remove(key);
      _markDraftDirty();
    });
  }

  void _loadDraftIntoEditors(ApiWorkflowDraft draft) {
    _draftMethodController.text = normalizedWorkflowMethod(draft.method);
    _draftEndpointController.text = draft.endpoint;
    _draftSuccessRuleController.text = draft.successRule;
    _draftHeadersController.text = workflowHeadersText(draft.headers);
    _draftQueryController.text = workflowQueryText(draft.queryParams);
    _draftBodyController.text = draft.bodyTemplate;
    _draftTimeoutController.text = draft.timeoutSeconds.toString();
    _draftRetryController.text = draft.retryCount.toString();
    _draftInputKindsController.text = workflowInputKindsText(draft.inputKinds);
    _workflowCreatorType = workflowCreatorTypes.contains(draft.primaryType)
        ? draft.primaryType
        : workflowCreatorTypeFromInputKinds(draft.inputKinds);
    final keys = <String>{
      'title',
      'content',
      'author',
      'source_url',
      'images',
      'video',
      'audio',
      ...draft.fields.keys,
    };
    for (final key in keys) {
      _fieldControllers.putIfAbsent(key, () => TextEditingController()).text =
          draft.fields[key] ?? '';
    }
    final templateFields = parseWorkflowBodyTemplateFields(draft.notes);
    final renderModes = parseWorkflowBodyTemplateRenderModes(draft.notes);
    final availableFields = <String>{
      ...workflowBodyTemplateDefaultFields,
      ...draft.fields.keys,
    };
    _bodyTemplateOrder
      ..clear()
      ..addAll(
        templateFields.isEmpty
            ? workflowBodyTemplateDefaultFields
            : templateFields,
      )
      ..addAll(
        availableFields.where((field) => !_bodyTemplateOrder.contains(field)),
      );
    _bodyTemplateSelected
      ..clear()
      ..addAll(
        templateFields.isEmpty
            ? availableFields.where(
                (field) => const {
                  'content',
                  'markdown',
                  'transcript',
                  'images',
                  'attachments',
                  'tables',
                }.contains(field),
              )
            : templateFields,
      );
    _bodyTemplateRenderModes
      ..clear()
      ..addAll(renderModes);
    _parameterRoles
      ..clear()
      ..addAll({
        ...inferWorkflowParameterRoles(draft),
        ...draft.parameterRoles,
      });
    for (final entry in draft.parameterOptions.entries) {
      _parameterOptionControllers
          .putIfAbsent(entry.key, () => TextEditingController())
          .text = entry.value.join(
        ', ',
      );
    }
    _responseRoles
      ..clear()
      ..addAll({
        ...inferWorkflowResponseRoles(draft.fields),
        ...draft.responseRoles,
      });
  }

  Widget _workflowBuilderPage() {
    final creatingWorkflow =
        _editingWorkflow == null && !_editingPresetWorkflow;
    if (creatingWorkflow) {
      return _workflowCreatorPrototypePage();
    }
    final progressiveCreation = creatingWorkflow && _draft != null;
    bool showCreationStep(int step) =>
        !progressiveCreation || _workflowCreationStep == step;
    final title = creatingWorkflow ? 'AI 新增工作流' : '编辑工作流';
    final subtitle = creatingWorkflow
        ? '用自然语言说明 API，生成可确认、可测试、可发布的 mdAll 工作流。'
        : _editingPresetWorkflow
        ? '正在编辑内置预设。保存后会另存为用户工作流，不会改写内置模板。'
        : '修改请求配置、字段语义、正文模板和测试状态。只影响未来新生成的笔记。';
    return ListView(
      key: const ValueKey('api-workflow-builder'),
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      children: [
        Row(
          children: [
            IconButton(
              tooltip: '返回 API Studio',
              onPressed: _backToWorkflowDashboard,
              icon: const Icon(Symbols.arrow_back),
            ),
            Expanded(
              child: _SectionHeading(title: title, subtitle: subtitle),
            ),
          ],
        ),
        Card(
          margin: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      creatingWorkflow ? Symbols.forum : Symbols.edit_note,
                      color: _sage,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        creatingWorkflow ? '对话式生成配置' : '工作流概览',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final type in workflowCreatorTypes)
                      ChoiceChip(
                        selected: _workflowCreatorType == type,
                        label: Text(workflowCreatorTypeLabel(type)),
                        onSelected: (_) {
                          setState(() {
                            _workflowCreatorType = type;
                            _draft = _draft?.copyWith(
                              primaryType: type,
                              inputKinds: workflowCreatorInputKinds(type),
                            );
                            if (!creatingWorkflow) {
                              _markDraftDirty();
                            }
                            _draftInputKindsController.text =
                                workflowInputKindsText(
                                  workflowCreatorInputKinds(type),
                                );
                            if (_workflowNameController.text.trim().isEmpty ||
                                workflowCreatorTypes
                                    .map(workflowCreatorDefaultName)
                                    .contains(
                                      _workflowNameController.text.trim(),
                                    ) ||
                                _workflowNameController.text.trim() ==
                                    '自定义剪藏 API') {
                              _workflowNameController.text =
                                  workflowCreatorDefaultName(type);
                            }
                          });
                        },
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    SizedBox(
                      width: 280,
                      child: TextField(
                        controller: _workflowNameController,
                        decoration: InputDecoration(
                          labelText: creatingWorkflow ? '工作流名称（非必填）' : '工作流名称',
                          hintText: workflowCreatorDefaultName(
                            _workflowCreatorType,
                          ),
                          prefixIcon: const Icon(Symbols.badge),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 420,
                      child: TextField(
                        controller: creatingWorkflow
                            ? _workflowEndpointController
                            : _draftEndpointController,
                        onChanged: (_) {
                          if (!creatingWorkflow) {
                            setState(_markDraftDirty);
                          }
                        },
                        decoration: InputDecoration(
                          labelText: creatingWorkflow
                              ? 'Endpoint（可选）'
                              : 'API 地址',
                          hintText: 'https://api.example.com/extract',
                          prefixIcon: const Icon(Symbols.api),
                        ),
                      ),
                    ),
                  ],
                ),
                if (creatingWorkflow) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _workflowSampleController,
                    minLines: 6,
                    maxLines: 12,
                    decoration: InputDecoration(
                      alignLabelWithHint: true,
                      labelText: _draft == null
                          ? 'API 使用说明（必填）'
                          : '继续告诉 AI 要怎么修改',
                      hintText: _draft == null
                          ? '例如：发送 POST 到 https://api.example.com/extract，Header 里带 Authorization，Body 里 url 是要抓取的链接，返回 data.title / data.content / data.images...'
                          : '例如：改成 POST；body.url 是被处理对象；data.text 是正文；图片放到正文最后；添加 *toutiao.com* 匹配规则...',
                      prefixIcon: const Icon(Symbols.description),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (creatingWorkflow)
                      FilledButton.icon(
                        onPressed: _inferringDraft ? null : _inferDraft,
                        icon: _inferringDraft
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Symbols.auto_awesome),
                        label: Text(
                          _inferringDraft
                              ? 'AI 正在处理'
                              : (_draft == null ? '提交给 AI 生成工作流' : '发送修改给 AI'),
                        ),
                      ),
                    if (!creatingWorkflow)
                      OutlinedButton.icon(
                        onPressed: _draft == null
                            ? null
                            : () => setState(
                                () => _requestDesignerExpanded =
                                    !_requestDesignerExpanded,
                              ),
                        icon: Icon(
                          _requestDesignerExpanded
                              ? Symbols.expand_less
                              : Symbols.tune,
                        ),
                        label: Text(
                          _requestDesignerExpanded ? '收起请求配置' : '高级模式',
                        ),
                      ),
                    OutlinedButton.icon(
                      onPressed: _draft == null ? null : _copyDraft,
                      icon: const Icon(Symbols.content_copy),
                      label: const Text('复制配置'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _draft == null ? null : _saveEditedDraft,
                      icon: const Icon(Symbols.save),
                      label: const Text('保存/发布工作流'),
                    ),
                  ],
                ),
                if (creatingWorkflow &&
                    _workflowCreatorMessages.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _WorkflowCreatorTimeline(messages: _workflowCreatorMessages),
                ],
                if (_draftError != null) ...[
                  const SizedBox(height: 12),
                  _InlineNotice(
                    icon: Symbols.error,
                    color: _rust,
                    text: _draftError!,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (creatingWorkflow) ...[
          _WorkflowCreationStepBar(
            currentStep: _workflowCreationStep,
            onStepChanged: (step) =>
                setState(() => _workflowCreationStep = step),
          ),
          const SizedBox(height: 12),
        ],
        if (_draft != null) ...[
          if (showCreationStep(progressiveCreation ? 3 : 0)) ...[
            if (progressiveCreation)
              _WorkflowCreationRequestPanel(
                draft: _editedDraft() ?? _draft!,
                methodController: _draftMethodController,
                endpointController: _draftEndpointController,
                successRuleController: _draftSuccessRuleController,
                inputKindsController: _draftInputKindsController,
                onImportCurl: _importCurlIntoDraft,
                onChanged: () => setState(_markDraftDirty),
              )
            else
              AnimatedCrossFade(
                firstChild: _RequestDesignerCollapsedSummary(
                  draft: _editedDraft() ?? _draft!,
                  onOpen: () => setState(() => _requestDesignerExpanded = true),
                ),
                secondChild: _WorkflowDraftPanel(
                  draft: _editedDraft() ?? _draft!,
                  methodController: _draftMethodController,
                  endpointController: _draftEndpointController,
                  successRuleController: _draftSuccessRuleController,
                  headersController: _draftHeadersController,
                  queryController: _draftQueryController,
                  bodyController: _draftBodyController,
                  timeoutController: _draftTimeoutController,
                  retryController: _draftRetryController,
                  inputKindsController: _draftInputKindsController,
                  fieldControllers: _fieldControllers,
                  onImportCurl: _importCurlIntoDraft,
                  onChanged: () => setState(_markDraftDirty),
                ),
                crossFadeState: _requestDesignerExpanded
                    ? CrossFadeState.showSecond
                    : CrossFadeState.showFirst,
                duration: const Duration(milliseconds: 180),
                firstCurve: Curves.easeOutCubic,
                secondCurve: Curves.easeOutCubic,
                sizeCurve: Curves.easeOutCubic,
              ),
            const SizedBox(height: 12),
            _WorkflowUrlMatchRulesPanel(
              draft: _editedDraft() ?? _draft!,
              onChanged: (rules) {
                final current = _editedDraft() ?? _draft!;
                final next = current.copyWith(
                  notes: upsertWorkflowUrlMatchRulesNotes(
                    notes: current.notes,
                    rules: rules,
                  ),
                );
                setState(() {
                  _draft = next;
                  _markDraftDirty();
                });
                _loadDraftIntoEditors(_draft ?? next);
              },
            ),
          ],
          if (showCreationStep(progressiveCreation ? 3 : 1)) ...[
            _WorkflowParameterSemanticsPanel(
              parameters: workflowRequestParameters(_editedDraft() ?? _draft!),
              roles: _parameterRoles,
              optionControllers: _parameterOptionControllers,
              onAddParameter: _addWorkflowParameter,
              onDeleteParameter: _deleteWorkflowParameter,
              onRoleChanged: (key, role) {
                setState(() {
                  _parameterRoles[key] = role;
                  _markDraftDirty();
                });
              },
              onValueChanged: (key, value) {
                setState(() {
                  _updateWorkflowParameterValue(key, value);
                  _markDraftDirty();
                });
              },
              onOptionsChanged: () => setState(() {
                _markDraftDirty();
              }),
            ),
          ],
          if (showCreationStep(progressiveCreation ? 4 : 2)) ...[
            _WorkflowResponseSemanticsPanel(
              fields: (_editedDraft() ?? _draft!).fields,
              roles: _responseRoles,
              onAddField: _addWorkflowResponseField,
              onDeleteField: _deleteWorkflowResponseField,
              onRoleChanged: (key, role) {
                setState(() {
                  _responseRoles[key] = role;
                  _markDraftDirty();
                });
              },
            ),
          ],
          if (showCreationStep(progressiveCreation ? 5 : 3)) ...[
            _WorkflowBodyTemplatePanel(
              source: workflowBodyTemplateSource(
                (_editedDraft() ?? _draft!).notes,
              ),
              order: _bodyTemplateOrder,
              selected: _bodyTemplateSelected,
              renderModes: _bodyTemplateRenderModes,
              onSelectedChanged: (field, selected) {
                setState(() {
                  if (selected) {
                    _bodyTemplateSelected.add(field);
                  } else {
                    _bodyTemplateSelected.remove(field);
                  }
                  _markDraftDirty();
                });
              },
              onMove: (field, delta) {
                setState(() {
                  final index = _bodyTemplateOrder.indexOf(field);
                  if (index < 0) return;
                  final next = index + delta;
                  if (next < 0 || next >= _bodyTemplateOrder.length) return;
                  final item = _bodyTemplateOrder.removeAt(index);
                  _bodyTemplateOrder.insert(next, item);
                  _markDraftDirty();
                });
              },
              onRenderModeChanged: (field, mode) {
                setState(() {
                  _bodyTemplateRenderModes[field] = mode;
                  _markDraftDirty();
                });
              },
            ),
          ],
          if (showCreationStep(progressiveCreation ? 5 : 4)) ...[
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _workflowTestInputController,
                    decoration: const InputDecoration(
                      labelText: '测试输入',
                      hintText: '粘贴链接、附件 URL 或 API 要求的输入',
                      prefixIcon: Icon(Symbols.science),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: _testingDraft ? null : _testDraft,
                  icon: _testingDraft
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Symbols.play_arrow),
                  label: Text(_testingDraft ? '正在测试' : '测试当前配置'),
                ),
              ],
            ),
            if (_draftTestResult != null) ...[
              const SizedBox(height: 12),
              _ApiTestResultPanel(
                result: _draftTestResult!,
                onApplySuggestedFields:
                    _draftTestResult!.suggestedFields.isEmpty
                    ? null
                    : () => _applySuggestedFields(
                        _draftTestResult!.suggestedFields,
                      ),
              ),
            ],
          ],
          if (progressiveCreation) ...[
            const SizedBox(height: 12),
            _WorkflowCreationStepFooter(
              currentStep: _workflowCreationStep,
              onStepChanged: (step) =>
                  setState(() => _workflowCreationStep = step),
            ),
          ],
        ] else if (creatingWorkflow) ...[
          _WorkflowCreationStepFooter(
            currentStep: _workflowCreationStep,
            onStepChanged: (step) =>
                setState(() => _workflowCreationStep = step),
          ),
        ],
      ],
    );
  }

  Widget _workflowCreatorPrototypePage() {
    final draft = _editedDraft() ?? _draft;
    final hasDraft = draft != null;
    final step = _workflowCreationStep.clamp(
      0,
      workflowCreationStepLabels.length - 1,
    );
    final showProgress = step > 0 || hasDraft;
    return Container(
      key: const ValueKey('api-workflow-prototype-creator'),
      color: const Color(0xFFFBFBF9),
      child: Column(
        children: [
          _WorkflowPrototypeAppBar(
            title: '新建工作流',
            currentStep: step,
            showProgress: showProgress,
            primaryLabel: _workflowPrototypePrimaryLabel(step, hasDraft),
            primaryEnabled: _workflowPrototypePrimaryEnabled(step, hasDraft),
            busy: _inferringDraft || _testingDraft,
            onBack: step == 0
                ? _backToWorkflowDashboard
                : _workflowPrototypeBack,
            onPrimary: () => _workflowPrototypeNext(step, hasDraft),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
                  children: [
                    if (step == 0) _workflowPrototypeTypeStep(),
                    if (step == 1) _workflowPrototypeNameStep(),
                    if (step == 2) _workflowPrototypeInstructionsStep(),
                    if (hasDraft && step == 3)
                      _workflowPrototypeRequestStep(draft),
                    if (hasDraft && step == 4)
                      _workflowPrototypeResponseStep(draft),
                    if (hasDraft && step == 5)
                      _workflowPrototypeTestStep(draft),
                    if (_draftError != null) ...[
                      const SizedBox(height: 12),
                      _InlineNotice(
                        icon: Symbols.error,
                        color: _rust,
                        text: _draftError!,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _workflowPrototypePrimaryLabel(int step, bool hasDraft) {
    if (_inferringDraft) return 'AI 处理中...';
    if (_testingDraft) return '运行中...';
    if (step == 0) return '下一步';
    if (step == 2 && !hasDraft) return '生成配置';
    if (step == 5) return _draftTestResult?.ok == true ? '完成' : '测试';
    return '下一步';
  }

  bool _workflowPrototypePrimaryEnabled(int step, bool hasDraft) {
    if (_inferringDraft || _testingDraft) return false;
    if (step == 2 && !hasDraft) {
      return _workflowSampleController.text.trim().isNotEmpty;
    }
    if (step == 5) return true;
    return true;
  }

  void _workflowPrototypeBack() {
    setState(() {
      if (_workflowCreationStep > 0) {
        _workflowCreationStep -= 1;
      }
    });
  }

  void _workflowPrototypeNext(int step, bool hasDraft) {
    if (step == 2 && !hasDraft) {
      unawaited(_inferDraft());
      return;
    }
    if (step == 5) {
      if (_draftTestResult?.ok == true) {
        unawaited(_saveEditedDraft());
      } else {
        unawaited(_testDraft());
      }
      return;
    }
    setState(() {
      _workflowCreationStep = math.min(
        step + 1,
        workflowCreationStepLabels.length - 1,
      );
    });
  }

  Widget _workflowPrototypeTypeStep() {
    return _WorkflowPrototypeAiMessage(
      children: [
        const Text('你好！我会帮你配置一个新的 API 工作流。'),
        const SizedBox(height: 8),
        const Text('请选择你要配置的工作流类型：'),
        const SizedBox(height: 12),
        _WorkflowPrototypeTypeGrid(
          selectedType: _workflowCreatorType,
          onSelect: (type) {
            setState(() {
              _workflowCreatorType = type;
              _workflowNameController.text = workflowCreatorDefaultName(type);
              _workflowCreatorMessages.add(
                _WorkflowCreatorMessage(
                  isUser: true,
                  text: workflowCreatorTypeLabel(type),
                ),
              );
              _workflowCreationStep = 1;
            });
            unawaited(_persistCreatorSession());
          },
        ),
      ],
    );
  }

  Widget _workflowPrototypeNameStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _WorkflowPrototypeUserMessage(
          text: workflowCreatorTypeLabel(_workflowCreatorType),
        ),
        const SizedBox(height: 16),
        _WorkflowPrototypeAiMessage(
          children: [
            const Text('好的。先给这个工作流起个名字，也可以留空，后面我会根据 API 说明自动生成。'),
            const SizedBox(height: 12),
            _WorkflowPrototypeEditableCard(
              title: 'API 标题',
              child: TextField(
                controller: _workflowNameController,
                decoration: InputDecoration(
                  hintText: workflowCreatorDefaultName(_workflowCreatorType),
                ),
                onChanged: (_) => unawaited(_persistCreatorSession()),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _workflowPrototypeInstructionsStep() {
    return _WorkflowPrototypeAiMessage(
      children: [
        const Text('请把 API 使用说明发给我。可以是自然语言、接口文档、curl、Swagger 片段或示例 JSON。'),
        const SizedBox(height: 12),
        _WorkflowPrototypeEditableCard(
          title: 'API 使用说明',
          child: TextField(
            controller: _workflowSampleController,
            minLines: 7,
            maxLines: 12,
            onChanged: (_) {
              setState(() {});
              unawaited(_persistCreatorSession());
            },
            decoration: const InputDecoration(
              hintText:
                  '例如：发送 POST 到 https://api.example.com/extract，Body 里的 url 是要抓取的链接，返回 data.title / data.content / data.images...',
              alignLabelWithHint: true,
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text('确认后点击右上角「生成配置」，我会先生成可编辑草稿。'),
      ],
    );
  }

  Widget _workflowPrototypeRequestStep(ApiWorkflowDraft draft) {
    return _WorkflowPrototypeAiMessage(
      children: [
        const Text('太好了！根据你的描述，我已经解析出以下请求配置。请确认信息是否正确，你可以直接修改：'),
        const SizedBox(height: 12),
        _WorkflowPrototypeEditableCard(
          title: 'API 标题',
          child: TextField(
            controller: _workflowNameController,
            onChanged: (_) => setState(_markDraftDirty),
          ),
        ),
        _WorkflowPrototypeEditableCard(
          title: '基础请求',
          child: Column(
            children: [
              DropdownButtonFormField<String>(
                initialValue: normalizedWorkflowMethod(
                  _draftMethodController.text,
                ),
                decoration: const InputDecoration(labelText: '请求方式'),
                items: const [
                  DropdownMenuItem(value: 'GET', child: Text('GET')),
                  DropdownMenuItem(value: 'POST', child: Text('POST')),
                  DropdownMenuItem(value: 'PUT', child: Text('PUT')),
                  DropdownMenuItem(value: 'PATCH', child: Text('PATCH')),
                  DropdownMenuItem(value: 'DELETE', child: Text('DELETE')),
                ],
                onChanged: (value) {
                  _draftMethodController.text = value ?? 'GET';
                  setState(_markDraftDirty);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _draftEndpointController,
                onChanged: (_) => setState(_markDraftDirty),
                decoration: const InputDecoration(
                  labelText: 'API 地址',
                  hintText: 'https://api.example.com/extract',
                ),
              ),
            ],
          ),
        ),
        _WorkflowPrototypeEditableCard(
          title: '请求参数',
          child: _WorkflowPrototypeParameterList(
            parameters: workflowRequestParameters(draft),
            roles: _parameterRoles,
            optionControllers: _parameterOptionControllers,
            onAddParameter: _addWorkflowParameter,
            onDeleteParameter: _deleteWorkflowParameter,
            onRoleChanged: (key, role) {
              setState(() {
                _parameterRoles[key] = role;
                _markDraftDirty();
              });
            },
            onValueChanged: (key, value) {
              setState(() {
                _updateWorkflowParameterValue(key, value);
                _markDraftDirty();
              });
            },
            onOptionsChanged: () => setState(_markDraftDirty),
          ),
        ),
        if (draft.inputKinds.contains('link') ||
            _workflowCreatorType == 'link_capture')
          _WorkflowPrototypeEditableCard(
            title: '链接匹配规则',
            child: _WorkflowUrlMatchRulesPanel(
              draft: draft,
              onChanged: (rules) {
                final current = _editedDraft() ?? _draft!;
                final next = current.copyWith(
                  notes: upsertWorkflowUrlMatchRulesNotes(
                    notes: current.notes,
                    rules: rules,
                  ),
                );
                setState(() {
                  _draft = next;
                  _markDraftDirty();
                });
                _loadDraftIntoEditors(_draft ?? next);
              },
            ),
          ),
        const SizedBox(height: 4),
        const Text('确认无误后，点击右上角「下一步」继续配置返回参数映射。'),
      ],
    );
  }

  Widget _workflowPrototypeResponseStep(ApiWorkflowDraft draft) {
    return _WorkflowPrototypeAiMessage(
      children: [
        const Text('现在确认 API 返回字段分别代表什么。你可以修改含义、新增字段或删除误识别字段。'),
        const SizedBox(height: 12),
        _WorkflowPrototypeEditableCard(
          title: '返回字段',
          child: _WorkflowPrototypeResponseList(
            fields: draft.fields,
            roles: _responseRoles,
            onAddField: _addWorkflowResponseField,
            onDeleteField: _deleteWorkflowResponseField,
            onRoleChanged: (key, role) {
              setState(() {
                _responseRoles[key] = role;
                _markDraftDirty();
              });
            },
          ),
        ),
        _WorkflowPrototypeEditableCard(
          title: '正文模板',
          child: _WorkflowBodyTemplatePanel(
            source: workflowBodyTemplateSource(draft.notes),
            order: _bodyTemplateOrder,
            selected: _bodyTemplateSelected,
            renderModes: _bodyTemplateRenderModes,
            onSelectedChanged: (field, selected) {
              setState(() {
                if (selected) {
                  _bodyTemplateSelected.add(field);
                } else {
                  _bodyTemplateSelected.remove(field);
                }
                _markDraftDirty();
              });
            },
            onMove: (field, delta) {
              setState(() {
                final index = _bodyTemplateOrder.indexOf(field);
                if (index < 0) return;
                final next = index + delta;
                if (next < 0 || next >= _bodyTemplateOrder.length) return;
                final item = _bodyTemplateOrder.removeAt(index);
                _bodyTemplateOrder.insert(next, item);
                _markDraftDirty();
              });
            },
            onRenderModeChanged: (field, mode) {
              setState(() {
                _bodyTemplateRenderModes[field] = mode;
                _markDraftDirty();
              });
            },
          ),
        ),
      ],
    );
  }

  Widget _workflowPrototypeTestStep(ApiWorkflowDraft draft) {
    final result = _draftTestResult;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _WorkflowPrototypeSectionTitle('测试运行'),
        _WorkflowPrototypeEditableCard(
          title: '测试对象',
          child: Column(
            children: [
              TextField(
                controller: _workflowTestInputController,
                decoration: InputDecoration(
                  labelText:
                      workflowCreatorInputKinds(
                        _workflowCreatorType,
                      ).contains('link')
                      ? '请提供测试对象（链接）'
                      : '请提供测试对象',
                  hintText: '粘贴链接、附件 URL 或 API 要求的输入',
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 44,
                child: FilledButton.icon(
                  onPressed: _testingDraft ? null : _testDraft,
                  icon: _testingDraft
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Symbols.play_arrow),
                  label: Text(_testingDraft ? '运行中...' : '运行测试'),
                ),
              ),
            ],
          ),
        ),
        if (result != null) ...[
          _WorkflowPrototypeResultCard(result: result),
          const _WorkflowPrototypeSectionTitle('预览效果'),
          _WorkflowPrototypePreviewCard(result: result),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton.icon(
              onPressed: result.ok ? _saveEditedDraft : null,
              icon: const Icon(Symbols.check),
              label: const Text('确认无误，完成配置'),
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_workflowBuilderOpen) {
      return _workflowBuilderPage();
    }
    return switch (_studioSection) {
      _ApiStudioSection.home => _apiStudioHomePage(),
      _ApiStudioSection.workflows => _apiStudioWorkflowsPage(),
      _ApiStudioSection.logs => _apiStudioLogsPage(),
    };
  }

  Widget _apiStudioHomePage() {
    return ListView(
      key: const ValueKey('api'),
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      children: [
        const _SectionHeading(
          title: 'Legacy 工作流调试',
          subtitle: '旧 Workflows 配置仅供查看、测试和导出，不再参与普通剪藏/OCR 路由。',
        ),
        _ApiStudioMenuCard(
          icon: Symbols.edit_note,
          title: '编辑已有工作流',
          subtitle: '统一管理小红书预设和用户新增工作流，查看优先级、适用链接和测试状态。',
          badge:
              '${widget.savedWorkflows.length + widget.templates.length} 个工作流',
          onTap: () =>
              setState(() => _studioSection = _ApiStudioSection.workflows),
        ),
        const SizedBox(height: 12),
        _ApiStudioMenuCard(
          icon: Symbols.add_comment,
          title: '新建工作流',
          subtitle: '进入独立 AI 对话室，粘贴 API 文档、curl、Swagger 或自然语言说明。',
          badge: 'AI 对话式创建',
          onTap: () => _openWorkflowCreator(),
        ),
        if (widget.creatorSessions.isNotEmpty) ...[
          const SizedBox(height: 12),
          const _NavSectionTitle('未完成草稿'),
          for (final session in widget.creatorSessions.take(5))
            _WorkflowCreatorSessionTile(
              session: session,
              onResume: () => _resumeCreatorSession(session),
              onDelete: () => widget.onDeleteCreatorSession(session.id),
            ),
        ],
        const SizedBox(height: 12),
        _ApiStudioMenuCard(
          icon: Symbols.receipt_long,
          title: '日志',
          subtitle: '查看历史成功、失败、降级和跳过记录；点开单条后再分析错误。',
          badge: '${widget.diagnostics.length} 条诊断',
          onTap: () => setState(() => _studioSection = _ApiStudioSection.logs),
        ),
      ],
    );
  }

  Widget _apiStudioWorkflowsPage() {
    return ListView(
      key: const ValueKey('api-workflow-directory'),
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      children: [
        _ApiStudioSubpageHeader(
          title: '编辑已有工作流',
          subtitle: '预设和用户工作流使用同一种目录与详情页。',
          onBack: () => setState(() => _studioSection = _ApiStudioSection.home),
          action: FilledButton.icon(
            onPressed: () => _openWorkflowCreator(),
            icon: const Icon(Symbols.add),
            label: const Text('新建工作流'),
          ),
        ),
        _WorkflowDirectoryPanel(
          templates: widget.templates,
          workflows: widget.savedWorkflows,
          onEditTemplate: _loadTemplateAsDraft,
          onEnabledChanged: widget.onWorkflowEnabledChanged,
          onPriorityChanged: widget.onWorkflowPriorityChanged,
          onEditWorkflow: _openWorkflowEditor,
          onDuplicate: widget.onWorkflowDuplicate,
          onDelete: widget.onWorkflowDelete,
        ),
      ],
    );
  }

  Widget _apiStudioLogsPage() {
    final selected = _selectedDiagnostic;
    final visibleDiagnostics = widget.diagnostics
        .take(_visibleLogCount)
        .toList(growable: false);
    final hasMoreLogs = widget.diagnostics.length > visibleDiagnostics.length;
    return ListView(
      key: const ValueKey('api-workflow-logs'),
      controller: _workflowLogScrollController,
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
      children: [
        _ApiStudioSubpageHeader(
          title: '日志',
          subtitle: '滚动查看历史日志。点击某一条后，只分析这一条错误。',
          onBack: () => setState(() => _studioSection = _ApiStudioSection.home),
          action: OutlinedButton.icon(
            onPressed: _refreshWorkflowLogs,
            icon: const Icon(Symbols.refresh),
            label: const Text('刷新'),
          ),
        ),
        if (widget.diagnostics.isEmpty)
          const _InlineNotice(
            icon: Symbols.receipt_long,
            color: _sage,
            text: '暂无工作流日志。运行剪藏或测试工作流后会在这里出现记录。',
          )
        else ...[
          for (final diagnostic in visibleDiagnostics)
            _WorkflowLogTile(
              diagnostic: diagnostic,
              selected: identical(selected, diagnostic),
              onTap: () => setState(() => _selectedDiagnostic = diagnostic),
            ),
          if (hasMoreLogs)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Center(
                child: OutlinedButton.icon(
                  onPressed: () => setState(_loadMoreWorkflowLogs),
                  icon: const Icon(Symbols.expand_more),
                  label: Text(
                    '加载更多日志（${visibleDiagnostics.length}/${widget.diagnostics.length}）',
                  ),
                ),
              ),
            ),
        ],
        if (selected != null) ...[
          const SizedBox(height: 12),
          _WorkflowSingleDiagnosticPanel(
            diagnostic: selected,
            advice:
                widget.debugAdviceKey == workflowDiagnosticIdentity(selected)
                ? widget.debugAdvice
                : null,
            debugging: widget.debugging,
            onDebug: () => widget.onDebugDiagnostics(selected),
          ),
        ],
      ],
    );
  }
}

class _ApiStudioMenuCard extends StatelessWidget {
  const _ApiStudioMenuCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(icon, color: _sage, size: 28),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(color: Color(0xFF667067)),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Chip(label: Text(badge)),
              const SizedBox(width: 6),
              const Icon(Symbols.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

class _ApiStudioSubpageHeader extends StatelessWidget {
  const _ApiStudioSubpageHeader({
    required this.title,
    required this.subtitle,
    required this.onBack,
    this.action,
  });

  final String title;
  final String subtitle;
  final VoidCallback onBack;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          IconButton(
            tooltip: '返回 API Studio',
            onPressed: onBack,
            icon: const Icon(Symbols.arrow_back),
          ),
          Expanded(
            child: _SectionHeading(title: title, subtitle: subtitle),
          ),
          ?action,
        ],
      ),
    );
  }
}

class _WorkflowDirectoryPanel extends StatelessWidget {
  const _WorkflowDirectoryPanel({
    required this.templates,
    required this.workflows,
    required this.onEditTemplate,
    required this.onEnabledChanged,
    required this.onPriorityChanged,
    required this.onEditWorkflow,
    required this.onDuplicate,
    required this.onDelete,
  });

  final List<ApiTemplate> templates;
  final List<SavedWorkflow> workflows;
  final ValueChanged<ApiTemplate> onEditTemplate;
  final Future<void> Function(SavedWorkflow workflow, bool enabled)
  onEnabledChanged;
  final Future<void> Function(SavedWorkflow workflow, int delta)
  onPriorityChanged;
  final ValueChanged<SavedWorkflow> onEditWorkflow;
  final Future<void> Function(SavedWorkflow workflow) onDuplicate;
  final Future<void> Function(SavedWorkflow workflow) onDelete;

  @override
  Widget build(BuildContext context) {
    final hasItems = templates.isNotEmpty || workflows.isNotEmpty;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Symbols.account_tree, color: _sage),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '工作流目录',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              '预设和用户工作流使用同一套目录入口；预设载入后会另存为用户工作流。',
              style: TextStyle(color: Color(0xFF667067)),
            ),
            const SizedBox(height: 12),
            if (!hasItems)
              const _InlineNotice(
                icon: Symbols.info,
                color: _sage,
                text: '还没有工作流。可以从新建工作流开始。',
              )
            else ...[
              for (final template in templates)
                _WorkflowDirectoryRow(
                  icon: Symbols.verified,
                  iconColor: _sage,
                  title: template.name,
                  badge: '预设',
                  detail:
                      '${workflowCreatorTypeLabel(apiTemplateWorkflowDraft(template).primaryType)} · 内置模板 · 测试状态由调用时决定',
                  endpoint: template.endpoint,
                  onEdit: () => onEditTemplate(template),
                  editLabel: '载入编辑',
                ),
              for (final workflow in workflows)
                _WorkflowDirectoryRow(
                  icon: workflow.draft.enabled
                      ? Symbols.play_circle
                      : Symbols.pause_circle,
                  iconColor: workflow.draft.enabled ? _sage : _rust,
                  title: workflow.draft.name,
                  badge: workflow.draft.enabled ? '启用' : '停用',
                  detail:
                      '${workflowCreatorTypeLabel(workflow.draft.primaryType)} · 优先级 ${workflow.draft.priority} · ${workflow.draft.method} · ${workflow.draft.testPassed ? '测试通过' : '待测试'} · 字段 ${workflow.draft.fields.length}',
                  endpoint: workflow.draft.endpoint.isEmpty
                      ? 'Endpoint 待填写'
                      : workflow.draft.endpoint,
                  onEdit: () => onEditWorkflow(workflow),
                  extraActions: [
                    IconButton(
                      tooltip: '复制工作流',
                      onPressed: () => onDuplicate(workflow),
                      icon: const Icon(Symbols.content_copy),
                    ),
                    IconButton(
                      tooltip: '上移优先级',
                      onPressed: () => onPriorityChanged(workflow, -1),
                      icon: const Icon(Symbols.keyboard_arrow_up),
                    ),
                    IconButton(
                      tooltip: '下移优先级',
                      onPressed: () => onPriorityChanged(workflow, 1),
                      icon: const Icon(Symbols.keyboard_arrow_down),
                    ),
                    IconButton(
                      tooltip: '删除工作流',
                      onPressed: () => onDelete(workflow),
                      icon: const Icon(Symbols.delete),
                    ),
                    Switch(
                      value: workflow.draft.enabled,
                      onChanged: (value) => onEnabledChanged(workflow, value),
                    ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _WorkflowDirectoryRow extends StatelessWidget {
  const _WorkflowDirectoryRow({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.badge,
    required this.detail,
    required this.endpoint,
    required this.onEdit,
    this.editLabel = '编辑',
    this.extraActions = const [],
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String badge;
  final String detail;
  final String endpoint;
  final VoidCallback onEdit;
  final String editLabel;
  final List<Widget> extraActions;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F5EE),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _line),
      ),
      child: Row(
        children: [
          Icon(icon, color: iconColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text(badge),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF667067)),
                ),
                Text(
                  endpoint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFF667067),
                    fontFamily: 'Menlo',
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: onEdit,
            icon: const Icon(Symbols.edit),
            label: Text(editLabel),
          ),
          ...extraActions,
        ],
      ),
    );
  }
}

class _WorkflowLogTile extends StatelessWidget {
  const _WorkflowLogTile({
    required this.diagnostic,
    required this.selected,
    required this.onTap,
  });

  final WorkflowRunDiagnostic diagnostic;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = diagnostic.ok ? _sage : _rust;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: selected ? _accentSoft : null,
      child: ListTile(
        onTap: onTap,
        leading: Icon(
          diagnostic.ok ? Symbols.check_circle : Symbols.error,
          color: color,
        ),
        title: Text(
          '${diagnostic.workflowName} · ${diagnostic.stage}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        subtitle: Text(
          diagnostic.message,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(DateFormat('MM-dd HH:mm').format(diagnostic.createdAt)),
            if (diagnostic.statusCode != null)
              Text(
                'HTTP ${diagnostic.statusCode}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
          ],
        ),
      ),
    );
  }
}

class _WorkflowCreatorSessionTile extends StatelessWidget {
  const _WorkflowCreatorSessionTile({
    required this.session,
    required this.onResume,
    required this.onDelete,
  });

  final WorkflowCreatorSession session;
  final VoidCallback onResume;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final title = session.name.trim().isEmpty
        ? workflowCreatorDefaultName(session.type)
        : session.name;
    final subtitle = session.instructions.trim().isEmpty
        ? '尚未填写 API 使用说明'
        : session.instructions.trim();
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(workflowCreatorTypeIcon(session.type), color: _sage),
        title: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w900),
        ),
        subtitle: Text(
          '${workflowCreatorTypeLabel(session.type)} · ${DateFormat('MM-dd HH:mm').format(session.updatedAt)} · $subtitle',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Wrap(
          spacing: 6,
          children: [
            OutlinedButton.icon(
              onPressed: onResume,
              icon: const Icon(Symbols.play_arrow),
              label: const Text('继续'),
            ),
            IconButton(
              tooltip: '删除草稿',
              onPressed: onDelete,
              icon: const Icon(Symbols.delete),
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkflowSingleDiagnosticPanel extends StatelessWidget {
  const _WorkflowSingleDiagnosticPanel({
    required this.diagnostic,
    required this.advice,
    required this.debugging,
    required this.onDebug,
  });

  final WorkflowRunDiagnostic diagnostic;
  final String? advice;
  final bool debugging;
  final VoidCallback onDebug;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  diagnostic.ok ? Symbols.check_circle : Symbols.error,
                  color: diagnostic.ok ? _sage : _rust,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    diagnostic.workflowName,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: debugging ? null : onDebug,
                  icon: debugging
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Symbols.auto_awesome),
                  label: Text(debugging ? '分析中' : '分析这一条'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _CodeLine(label: '阶段', value: diagnostic.stage),
            _CodeLine(label: '状态', value: diagnostic.ok ? '成功' : '失败或兜底'),
            if (diagnostic.statusCode != null)
              _CodeLine(label: 'HTTP', value: '${diagnostic.statusCode}'),
            _CodeLine(label: '信息', value: diagnostic.message),
            if (diagnostic.mappedFields.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text('字段映射', style: TextStyle(fontWeight: FontWeight.w900)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in diagnostic.mappedFields.entries)
                    Chip(label: Text('${entry.key}: ${entry.value}')),
                ],
              ),
            ],
            if (advice != null && advice!.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              _InlineNotice(
                icon: Symbols.auto_awesome,
                color: _sage,
                text: advice!,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _WorkflowCreatorMessage {
  const _WorkflowCreatorMessage({required this.isUser, required this.text});

  final bool isUser;
  final String text;
}

class _WorkflowCreatorTimeline extends StatelessWidget {
  const _WorkflowCreatorTimeline({required this.messages});

  final List<_WorkflowCreatorMessage> messages;

  @override
  Widget build(BuildContext context) {
    final visibleMessages = messages.length <= 12
        ? messages
        : messages.skip(messages.length - 12);
    return Column(
      children: [
        for (final message in visibleMessages)
          Align(
            alignment: message.isUser
                ? Alignment.centerRight
                : Alignment.centerLeft,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 680),
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: message.isUser ? _accentSoft : _paper2,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _line),
              ),
              child: Text(
                message.text,
                style: const TextStyle(color: Color(0xFF2C342F), height: 1.35),
              ),
            ),
          ),
      ],
    );
  }
}

class _WorkflowPrototypeAppBar extends StatelessWidget {
  const _WorkflowPrototypeAppBar({
    required this.title,
    required this.currentStep,
    required this.showProgress,
    required this.primaryLabel,
    required this.primaryEnabled,
    required this.busy,
    required this.onBack,
    required this.onPrimary,
  });

  final String title;
  final int currentStep;
  final bool showProgress;
  final String primaryLabel;
  final bool primaryEnabled;
  final bool busy;
  final VoidCallback onBack;
  final VoidCallback onPrimary;

  @override
  Widget build(BuildContext context) {
    final progress = ((currentStep + 1) / workflowCreationStepLabels.length)
        .clamp(0.05, 1.0);
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0x0F000000))),
      ),
      child: Row(
        children: [
          TextButton.icon(
            onPressed: onBack,
            icon: const Icon(Symbols.arrow_back, size: 18),
            label: Text(currentStep == 0 ? '返回' : '上一步'),
            style: TextButton.styleFrom(
              foregroundColor: const Color(0xFF5C5C5C),
              textStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (showProgress)
            Expanded(
              child: Container(
                height: 4,
                margin: const EdgeInsets.symmetric(horizontal: 12),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: const Color(0x0F000000),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: progress,
                    child: Container(color: _sage),
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          TextButton(
            onPressed: primaryEnabled ? onPrimary : null,
            style: TextButton.styleFrom(
              backgroundColor: primaryEnabled ? _sage : Colors.transparent,
              disabledForegroundColor: const Color(0xFF8A8A8A),
              foregroundColor: primaryEnabled ? Colors.white : _ink2,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(
                  color: primaryEnabled ? _sage : const Color(0x11000000),
                ),
              ),
              textStyle: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w900,
              ),
            ),
            child: busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(primaryLabel),
          ),
        ],
      ),
    );
  }
}

class _WorkflowPrototypeAiMessage extends StatelessWidget {
  const _WorkflowPrototypeAiMessage({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _WorkflowPrototypeAvatar(ai: true),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0x0F000000)),
            ),
            child: DefaultTextStyle(
              style: const TextStyle(
                color: _ink,
                fontSize: 14,
                height: 1.58,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: children,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _WorkflowPrototypeUserMessage extends StatelessWidget {
  const _WorkflowPrototypeUserMessage({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: _sage,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                height: 1.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        const _WorkflowPrototypeAvatar(ai: false),
      ],
    );
  }
}

class _WorkflowPrototypeAvatar extends StatelessWidget {
  const _WorkflowPrototypeAvatar({required this.ai});

  final bool ai;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: ai ? _accentSoft : _ink,
        shape: BoxShape.circle,
      ),
      child: Center(
        child: Icon(
          ai ? Symbols.smart_toy : Symbols.person,
          size: 17,
          color: ai ? _sage : Colors.white,
        ),
      ),
    );
  }
}

class _WorkflowPrototypeTypeGrid extends StatelessWidget {
  const _WorkflowPrototypeTypeGrid({
    required this.selectedType,
    required this.onSelect,
  });

  final String selectedType;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth < 420 ? 2 : 3;
        return GridView.count(
          crossAxisCount: columns,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.15,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final type in workflowCreatorTypes)
              _WorkflowPrototypeTypeCard(
                type: type,
                selected: selectedType == type,
                onTap: () => onSelect(type),
              ),
          ],
        );
      },
    );
  }
}

class _WorkflowPrototypeTypeCard extends StatelessWidget {
  const _WorkflowPrototypeTypeCard({
    required this.type,
    required this.selected,
    required this.onTap,
  });

  final String type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? _sage.withValues(alpha: 0.08) : Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? _sage : const Color(0x11000000),
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: _accentSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  workflowCreatorTypeIcon(type),
                  color: _sage,
                  size: 20,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                workflowCreatorTypeLabel(type),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: _ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WorkflowPrototypeEditableCard extends StatelessWidget {
  const _WorkflowPrototypeEditableCard({
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x0F000000)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Color(0xFF8A8A8A),
              fontSize: 13,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class _WorkflowPrototypeSectionTitle extends StatelessWidget {
  const _WorkflowPrototypeSectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        text,
        style: const TextStyle(
          color: Color(0xFF8A8A8A),
          fontSize: 13,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

class _WorkflowPrototypeParameterList extends StatelessWidget {
  const _WorkflowPrototypeParameterList({
    required this.parameters,
    required this.roles,
    required this.optionControllers,
    required this.onAddParameter,
    required this.onDeleteParameter,
    required this.onRoleChanged,
    required this.onValueChanged,
    required this.onOptionsChanged,
  });

  final Map<String, String> parameters;
  final Map<String, String> roles;
  final Map<String, TextEditingController> optionControllers;
  final ValueChanged<String> onAddParameter;
  final ValueChanged<String> onDeleteParameter;
  final void Function(String key, String role) onRoleChanged;
  final void Function(String key, String value) onValueChanged;
  final VoidCallback onOptionsChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (parameters.isEmpty)
          const _InlineNotice(
            icon: Symbols.info,
            color: _sage,
            text: 'AI 暂未识别到请求参数，你可以手动添加 Header、Query 或 Body 参数。',
          )
        else
          for (final entry in parameters.entries)
            _WorkflowPrototypeParameterItem(
              name: entry.key,
              value: entry.value,
              role: roles[entry.key] ??
                  inferWorkflowParameterRole(entry.key, entry.value),
              optionsController: optionControllers.putIfAbsent(
                entry.key,
                () => TextEditingController(),
              ),
              onRoleChanged: (role) => onRoleChanged(entry.key, role),
              onValueChanged: (value) => onValueChanged(entry.key, value),
              onOptionsChanged: onOptionsChanged,
              onDelete: () => onDeleteParameter(entry.key),
            ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _WorkflowPrototypeAddButton(
              label: '+ 添加 Header',
              onTap: () => onAddParameter('headers'),
            ),
            _WorkflowPrototypeAddButton(
              label: '+ 添加 Query',
              onTap: () => onAddParameter('query'),
            ),
            _WorkflowPrototypeAddButton(
              label: '+ 添加 Body',
              onTap: () => onAddParameter('body'),
            ),
          ],
        ),
      ],
    );
  }
}

class _WorkflowPrototypeParameterItem extends StatelessWidget {
  const _WorkflowPrototypeParameterItem({
    required this.name,
    required this.value,
    required this.role,
    required this.optionsController,
    required this.onRoleChanged,
    required this.onValueChanged,
    required this.onOptionsChanged,
    required this.onDelete,
  });

  final String name;
  final String value;
  final String role;
  final TextEditingController optionsController;
  final ValueChanged<String> onRoleChanged;
  final ValueChanged<String> onValueChanged;
  final VoidCallback onOptionsChanged;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final isSecret = role == 'credential';
    final canEditValue = role == 'credential' || role == 'fixed_value';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 4,
                      child: TextFormField(
                        initialValue: name,
                        readOnly: true,
                        style: const TextStyle(fontFamily: 'Menlo'),
                        decoration: const InputDecoration(
                          labelText: '参数名',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 6,
                      child: TextFormField(
                        initialValue: isSecret ? '••••••••' : value,
                        readOnly: !canEditValue,
                        obscureText: isSecret,
                        enableSuggestions: !isSecret,
                        autocorrect: false,
                        style: const TextStyle(fontFamily: 'Menlo'),
                        onChanged: onValueChanged,
                        decoration: InputDecoration(
                          labelText: isSecret
                              ? '凭据值'
                              : canEditValue
                              ? '参数值'
                              : '运行时填入',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: workflowParameterRoleLabels.containsKey(role)
                      ? role
                      : 'fixed_value',
                  decoration: const InputDecoration(labelText: '参数含义'),
                  items: [
                    for (final item in workflowParameterRoleLabels.entries)
                      DropdownMenuItem(
                        value: item.key,
                        child: Text(item.value),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) onRoleChanged(value);
                  },
                ),
                if (role == 'runtime_choice') ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: optionsController,
                    onChanged: (_) => onOptionsChanged(),
                    decoration: const InputDecoration(
                      labelText: '每次调用展示的可选项',
                      hintText: '选项 A, 选项 B, 选项 C',
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: _WorkflowPrototypeBadge(
                    text: workflowParameterRoleLabels[role] ?? '固定参数',
                    dynamic: role == 'input_object' ||
                        role == 'runtime_choice',
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: '删除参数',
            onPressed: onDelete,
            icon: const Icon(Symbols.close),
          ),
        ],
      ),
    );
  }
}

class _WorkflowPrototypeResponseList extends StatelessWidget {
  const _WorkflowPrototypeResponseList({
    required this.fields,
    required this.roles,
    required this.onAddField,
    required this.onDeleteField,
    required this.onRoleChanged,
  });

  final Map<String, String> fields;
  final Map<String, String> roles;
  final VoidCallback onAddField;
  final ValueChanged<String> onDeleteField;
  final void Function(String key, String role) onRoleChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (fields.isEmpty)
          const _InlineNotice(
            icon: Symbols.info,
            color: _sage,
            text: 'AI 暂未识别到返回字段，可以先新增字段，或在测试后应用识别建议。',
          )
        else
          for (final entry in fields.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                initialValue: entry.key,
                                readOnly: true,
                                style: const TextStyle(fontFamily: 'Menlo'),
                                decoration: const InputDecoration(
                                  labelText: '字段名',
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextFormField(
                                initialValue: entry.value,
                                readOnly: true,
                                style: const TextStyle(fontFamily: 'Menlo'),
                                decoration: const InputDecoration(
                                  labelText: '字段路径',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        DropdownButtonFormField<String>(
                          initialValue:
                              workflowResponseRoleLabels.containsKey(
                                roles[entry.key] ??
                                    inferWorkflowResponseRole(entry.key),
                              )
                              ? roles[entry.key] ??
                                    inferWorkflowResponseRole(entry.key)
                              : 'content',
                          decoration: const InputDecoration(labelText: '返回含义'),
                          items: [
                            for (final item
                                in workflowResponseRoleLabels.entries)
                              DropdownMenuItem(
                                value: item.key,
                                child: Text(item.value),
                              ),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              onRoleChanged(entry.key, value);
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: '删除返回字段',
                    onPressed: () => onDeleteField(entry.key),
                    icon: const Icon(Symbols.close),
                  ),
                ],
              ),
            ),
        const SizedBox(height: 8),
        _WorkflowPrototypeAddButton(label: '+ 添加返回字段', onTap: onAddField),
      ],
    );
  }
}

class _WorkflowPrototypeAddButton extends StatelessWidget {
  const _WorkflowPrototypeAddButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFF8A8A8A),
        side: const BorderSide(color: Color(0x1A000000)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
      ),
      child: Text(label),
    );
  }
}

class _WorkflowPrototypeBadge extends StatelessWidget {
  const _WorkflowPrototypeBadge({required this.text, this.dynamic = false});

  final String text;
  final bool dynamic;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: dynamic ? const Color(0xFFE3F2FD) : _accentSoft,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: dynamic ? const Color(0xFF1976D2) : _sage,
          fontSize: 10,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _WorkflowPrototypeResultCard extends StatelessWidget {
  const _WorkflowPrototypeResultCard({required this.result});

  final ApiTestResult result;

  @override
  Widget build(BuildContext context) {
    final color = result.ok ? _sage : _rust;
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x0F000000)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            color: result.ok ? _accentSoft : const Color(0xFFF8E9E5),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(
                  result.ok ? Symbols.check : Symbols.error,
                  color: color,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Text(
                  result.ok ? 'API 调用成功' : 'API 调用失败',
                  style: TextStyle(
                    color: color,
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _WorkflowPrototypeResultItem(label: '状态', value: result.message),
                for (final entry in result.mapped.entries)
                  _WorkflowPrototypeResultItem(
                    label: workflowResponseRoleLabels[entry.key] ?? entry.key,
                    value: entry.value,
                  ),
                if (result.previewJson.isNotEmpty)
                  _WorkflowPrototypeResultItem(
                    label: '原始返回预览',
                    value: result.previewJson,
                    mono: true,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkflowPrototypeResultItem extends StatelessWidget {
  const _WorkflowPrototypeResultItem({
    required this.label,
    required this.value,
    this.mono = false,
  });

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.only(bottom: 14),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Color(0x0F000000))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: Color(0xFF8A8A8A),
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: mono ? 8 : 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: _ink,
              fontSize: mono ? 12 : 13,
              height: 1.5,
              fontFamily: mono ? 'Menlo' : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkflowPrototypePreviewCard extends StatelessWidget {
  const _WorkflowPrototypePreviewCard({required this.result});

  final ApiTestResult result;

  @override
  Widget build(BuildContext context) {
    final title = result.mapped['title'] ?? result.mapped['标题'] ?? '未命名笔记';
    final author = result.mapped['author'] ?? result.mapped['作者'] ?? '未知作者';
    final content =
        result.mapped['content'] ??
        result.mapped['markdown'] ??
        result.mapped['正文'] ??
        result.message;
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0x0F000000)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: _ink,
              fontSize: 18,
              height: 1.3,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                '来源 ${result.mapped['platform'] ?? 'API'}',
                style: const TextStyle(color: Color(0xFF8A8A8A), fontSize: 12),
              ),
              Text(
                '作者 $author',
                style: const TextStyle(color: Color(0xFF8A8A8A), fontSize: 12),
              ),
              Text(
                DateFormat('yyyy.MM.dd').format(DateTime.now()),
                style: const TextStyle(color: Color(0xFF8A8A8A), fontSize: 12),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 12),
          Text(
            content,
            maxLines: 8,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14, height: 1.7, color: _ink),
          ),
        ],
      ),
    );
  }
}

const workflowCreationStepLabels = ['类型', '名称', '说明', '请求参数', '返回参数', '测试预览'];

class _WorkflowCreationStepBar extends StatelessWidget {
  const _WorkflowCreationStepBar({
    required this.currentStep,
    required this.onStepChanged,
  });

  final int currentStep;
  final ValueChanged<int> onStepChanged;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '创建过程分步确认',
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (
                  var index = 0;
                  index < workflowCreationStepLabels.length;
                  index++
                )
                  ChoiceChip(
                    selected: currentStep == index,
                    label: Text(
                      '${index + 1}. ${workflowCreationStepLabels[index]}',
                    ),
                    onSelected: (_) => onStepChanged(index),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WorkflowCreationStepFooter extends StatelessWidget {
  const _WorkflowCreationStepFooter({
    required this.currentStep,
    required this.onStepChanged,
  });

  final int currentStep;
  final ValueChanged<int> onStepChanged;

  @override
  Widget build(BuildContext context) {
    final canGoBack = currentStep > 0;
    final canGoNext = currentStep < workflowCreationStepLabels.length - 1;
    return Row(
      children: [
        OutlinedButton.icon(
          onPressed: canGoBack ? () => onStepChanged(currentStep - 1) : null,
          icon: const Icon(Symbols.arrow_back),
          label: const Text('上一步'),
        ),
        const Spacer(),
        Text(
          '当前：${workflowCreationStepLabels[currentStep]}',
          style: const TextStyle(
            color: Color(0xFF667067),
            fontWeight: FontWeight.w800,
          ),
        ),
        const Spacer(),
        FilledButton.icon(
          onPressed: canGoNext ? () => onStepChanged(currentStep + 1) : null,
          icon: const Icon(Symbols.arrow_forward),
          label: const Text('下一步'),
        ),
      ],
    );
  }
}

class _WorkflowUrlMatchRulesPanel extends StatefulWidget {
  const _WorkflowUrlMatchRulesPanel({
    required this.draft,
    required this.onChanged,
  });

  final ApiWorkflowDraft draft;
  final ValueChanged<List<String>> onChanged;

  @override
  State<_WorkflowUrlMatchRulesPanel> createState() =>
      _WorkflowUrlMatchRulesPanelState();
}

class _WorkflowUrlMatchRulesPanelState
    extends State<_WorkflowUrlMatchRulesPanel> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: workflowUrlMatchRulesText(widget.draft),
    );
  }

  @override
  void didUpdateWidget(_WorkflowUrlMatchRulesPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextText = workflowUrlMatchRulesText(widget.draft);
    if (nextText != _controller.text) {
      _controller.text = nextText;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isLinkWorkflow = widget.draft.inputKinds.contains('link');
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _paper2,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Symbols.route, color: _sage, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  '链接匹配规则',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            isLinkWorkflow
                ? '一行一个域名或通配规则。命中规则的链接会优先调用这个工作流。'
                : '非链接工作流通常不需要配置 URL 匹配规则。',
            style: const TextStyle(color: Color(0xFF667067), fontSize: 12),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _controller,
            minLines: 2,
            maxLines: 5,
            enabled: isLinkWorkflow,
            onChanged: (value) =>
                widget.onChanged(parseWorkflowUrlMatchRulesText(value)),
            decoration: const InputDecoration(
              labelText: '匹配规则',
              hintText: '*toutiao.com*\nmp.weixin.qq.com\nxiaohongshu.com',
              prefixIcon: Icon(Symbols.travel_explore),
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkflowParameterSemanticsPanel extends StatelessWidget {
  const _WorkflowParameterSemanticsPanel({
    required this.parameters,
    required this.roles,
    required this.optionControllers,
    required this.onAddParameter,
    required this.onDeleteParameter,
    required this.onRoleChanged,
    required this.onValueChanged,
    required this.onOptionsChanged,
  });

  final Map<String, String> parameters;
  final Map<String, String> roles;
  final Map<String, TextEditingController> optionControllers;
  final ValueChanged<String> onAddParameter;
  final ValueChanged<String> onDeleteParameter;
  final void Function(String key, String role) onRoleChanged;
  final void Function(String key, String value) onValueChanged;
  final VoidCallback onOptionsChanged;

  @override
  Widget build(BuildContext context) {
    return _WorkflowSemanticsShell(
      icon: Symbols.tune,
      title: '发送参数',
      subtitle: '确认每个参数是认证凭据、被处理对象、固定参数，还是每次调用都要选择。',
      emptyText: '当前请求没有可识别的 Header / Query / Body 参数。',
      actions: [
        OutlinedButton.icon(
          onPressed: () => onAddParameter('headers'),
          icon: const Icon(Symbols.add),
          label: const Text('新增 Header'),
        ),
        OutlinedButton.icon(
          onPressed: () => onAddParameter('query'),
          icon: const Icon(Symbols.add),
          label: const Text('新增 Query'),
        ),
        OutlinedButton.icon(
          onPressed: () => onAddParameter('body'),
          icon: const Icon(Symbols.add),
          label: const Text('新增 Body'),
        ),
      ],
      children: [
        for (final entry in parameters.entries)
          _WorkflowParameterRoleRow(
            name: entry.key,
            value: entry.value,
            role:
                roles[entry.key] ??
                inferWorkflowParameterRole(entry.key, entry.value),
            optionsController: optionControllers.putIfAbsent(
              entry.key,
              () => TextEditingController(),
            ),
            onRoleChanged: (role) => onRoleChanged(entry.key, role),
            onValueChanged: (value) => onValueChanged(entry.key, value),
            onOptionsChanged: onOptionsChanged,
            onDelete: () => onDeleteParameter(entry.key),
          ),
      ],
    );
  }
}

class _WorkflowParameterRoleRow extends StatelessWidget {
  const _WorkflowParameterRoleRow({
    required this.name,
    required this.value,
    required this.role,
    required this.optionsController,
    required this.onRoleChanged,
    required this.onValueChanged,
    required this.onOptionsChanged,
    required this.onDelete,
  });

  final String name;
  final String value;
  final String role;
  final TextEditingController optionsController;
  final ValueChanged<String> onRoleChanged;
  final ValueChanged<String> onValueChanged;
  final VoidCallback onOptionsChanged;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final isSecret = role == 'credential';
    final canEditValue = role == 'credential' || role == 'fixed_value';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _paper,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _line),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      isSecret ? '••••••••（加密凭据/敏感参数）' : value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF667067),
                        fontFamily: 'Menlo',
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 190,
                child: DropdownButtonFormField<String>(
                  initialValue: workflowParameterRoleLabels.containsKey(role)
                      ? role
                      : 'fixed_value',
                  decoration: const InputDecoration(labelText: '参数含义'),
                  items: [
                    for (final item in workflowParameterRoleLabels.entries)
                      DropdownMenuItem(
                        value: item.key,
                        child: Text(item.value),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) onRoleChanged(value);
                  },
                ),
              ),
              IconButton(
                tooltip: '删除参数',
                onPressed: onDelete,
                icon: const Icon(Symbols.delete),
              ),
            ],
          ),
          if (role == 'runtime_choice') ...[
            const SizedBox(height: 8),
            TextField(
              controller: optionsController,
              onChanged: (_) => onOptionsChanged(),
              decoration: const InputDecoration(
                labelText: '每次调用时展示的可选项',
                hintText: '选项 A, 选项 B, 选项 C',
                prefixIcon: Icon(Symbols.rule_settings),
              ),
            ),
          ] else ...[
            const SizedBox(height: 8),
            if (canEditValue)
              TextFormField(
                key: ValueKey('workflow-param-value-$name-$role'),
                initialValue: value,
                obscureText: isSecret,
                enableSuggestions: !isSecret,
                autocorrect: false,
                onChanged: onValueChanged,
                decoration: InputDecoration(
                  labelText: isSecret ? '凭据值' : '固定参数值',
                  helperText: isSecret
                      ? '保存到工作流配置时会遮挡展示；导出工作流时仍需注意不要包含密钥。'
                      : '这个值会在每次调用 API 时固定发送。',
                  prefixIcon: Icon(isSecret ? Symbols.password : Symbols.edit),
                ),
              )
            else
              _InlineNotice(
                icon: role == 'input_object'
                    ? Symbols.input
                    : Symbols.manufacturing,
                color: _sage,
                text: role == 'input_object'
                    ? '运行时由用户提交的链接、文件或媒体自动填入，不需要在这里填写固定值。'
                    : '系统生成参数会由 mdAll 在运行时自动填入。',
              ),
          ],
        ],
      ),
    );
  }
}

class _WorkflowResponseSemanticsPanel extends StatelessWidget {
  const _WorkflowResponseSemanticsPanel({
    required this.fields,
    required this.roles,
    required this.onAddField,
    required this.onDeleteField,
    required this.onRoleChanged,
  });

  final Map<String, String> fields;
  final Map<String, String> roles;
  final VoidCallback onAddField;
  final ValueChanged<String> onDeleteField;
  final void Function(String key, String role) onRoleChanged;

  @override
  Widget build(BuildContext context) {
    return _WorkflowSemanticsShell(
      icon: Symbols.account_tree,
      title: '返回内容',
      subtitle: '确认 API 返回字段分别对应标题、作者、正文、媒体、转写文本等 mdAll 语义。',
      emptyText: '当前还没有字段映射。请先在请求配置里填写字段路径，或运行测试后应用字段建议。',
      actions: [
        OutlinedButton.icon(
          onPressed: onAddField,
          icon: const Icon(Symbols.add),
          label: const Text('新增返回字段'),
        ),
      ],
      children: [
        for (final entry in fields.entries)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _paper,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _line),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entry.key,
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        entry.value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xFF667067),
                          fontFamily: 'Menlo',
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                SizedBox(
                  width: 190,
                  child: DropdownButtonFormField<String>(
                    initialValue:
                        workflowResponseRoleLabels.containsKey(
                          roles[entry.key] ??
                              inferWorkflowResponseRole(entry.key),
                        )
                        ? roles[entry.key] ??
                              inferWorkflowResponseRole(entry.key)
                        : 'content',
                    decoration: const InputDecoration(labelText: '返回含义'),
                    items: [
                      for (final item in workflowResponseRoleLabels.entries)
                        DropdownMenuItem(
                          value: item.key,
                          child: Text(item.value),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) onRoleChanged(entry.key, value);
                    },
                  ),
                ),
                IconButton(
                  tooltip: '删除返回字段',
                  onPressed: () => onDeleteField(entry.key),
                  icon: const Icon(Symbols.delete),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _WorkflowSemanticsShell extends StatelessWidget {
  const _WorkflowSemanticsShell({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.emptyText,
    required this.children,
    this.actions = const [],
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String emptyText;
  final List<Widget> children;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _paper2,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: _sage, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(color: Color(0xFF667067), fontSize: 12),
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
          const SizedBox(height: 10),
          if (children.isEmpty)
            Text(emptyText, style: const TextStyle(color: Color(0xFF667067)))
          else
            ...children,
        ],
      ),
    );
  }
}

class _WorkflowBodyTemplatePanel extends StatelessWidget {
  const _WorkflowBodyTemplatePanel({
    required this.source,
    required this.order,
    required this.selected,
    required this.renderModes,
    required this.onSelectedChanged,
    required this.onMove,
    required this.onRenderModeChanged,
  });

  final String source;
  final List<String> order;
  final Set<String> selected;
  final Map<String, String> renderModes;
  final void Function(String field, bool selected) onSelectedChanged;
  final void Function(String field, int delta) onMove;
  final void Function(String field, String mode) onRenderModeChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _paper2,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Symbols.article, color: _sage, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Markdown 模板',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            source == 'ai'
                ? 'AI 推荐模板：选择哪些返回参数写入 Markdown 正文，并调整展示顺序。'
                : '本地规则推荐：选择哪些返回参数写入 Markdown 正文，并调整展示顺序。',
            style: const TextStyle(color: Color(0xFF667067), fontSize: 12),
          ),
          const SizedBox(height: 10),
          for (final field in order)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              decoration: BoxDecoration(
                color: selected.contains(field) ? _accentSoft : _paper,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _line),
              ),
              child: Row(
                children: [
                  Checkbox(
                    value: selected.contains(field),
                    onChanged: (value) =>
                        onSelectedChanged(field, value ?? false),
                  ),
                  Expanded(
                    child: Text(
                      _workflowBodyFieldLabel(field),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  SizedBox(
                    width: 132,
                    child: DropdownButtonFormField<String>(
                      initialValue:
                          renderModes[field] ??
                          defaultWorkflowRenderMode(field),
                      decoration: const InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                      ),
                      items: [
                        for (final mode in workflowBodyTemplateRenderModes)
                          DropdownMenuItem(
                            value: mode,
                            child: Text(
                              workflowRenderModeLabel(mode),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: selected.contains(field)
                          ? (value) {
                              if (value != null) {
                                onRenderModeChanged(field, value);
                              }
                            }
                          : null,
                    ),
                  ),
                  IconButton(
                    tooltip: '上移',
                    onPressed: () => onMove(field, -1),
                    icon: const Icon(Symbols.keyboard_arrow_up),
                  ),
                  IconButton(
                    tooltip: '下移',
                    onPressed: () => onMove(field, 1),
                    icon: const Icon(Symbols.keyboard_arrow_down),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

String _workflowBodyFieldLabel(String field) {
  return switch (field) {
    'title' => '标题',
    'summary' => '摘要',
    'content' => '正文内容',
    'markdown' => 'Markdown 正文',
    'transcript' => '转写文本',
    'images' => '图片',
    'videos' => '视频',
    'audios' => '音频',
    'attachments' => '附件',
    'tables' => '表格',
    'tags' => '标签',
    'author' => '作者',
    'avatar' => '头像',
    'source_url' => '原文链接',
    'published_at' => '发布时间',
    'platform' => '平台',
    _ => field,
  };
}

const List<String> workflowBodyTemplateRenderModes = [
  'auto',
  'paragraph',
  'markdown',
  'gallery',
  'links',
  'attachment_list',
  'table',
  'transcript',
  'ocr',
];

String defaultWorkflowRenderMode(String field) {
  return switch (field) {
    'markdown' => 'markdown',
    'images' => 'gallery',
    'videos' || 'audios' || 'attachments' => 'attachment_list',
    'tables' => 'table',
    'transcript' => 'transcript',
    _ => 'auto',
  };
}

String normalizeWorkflowRenderMode(String value) {
  final text = value.trim().toLowerCase().replaceAll('-', '_');
  return switch (text) {
    'image' || 'images' || 'gallery' || 'grid' => 'gallery',
    'link' || 'links' || 'link_list' => 'links',
    'attachment' || 'attachments' || 'attachment_list' => 'attachment_list',
    'table' || 'tables' => 'table',
    'markdown' || 'md' || 'raw_markdown' => 'markdown',
    'transcript' || 'transcription' || 'stt' => 'transcript',
    'ocr' || 'ocr_block' => 'ocr',
    'paragraph' || 'text' || 'plain' => 'paragraph',
    _ => workflowBodyTemplateRenderModes.contains(text) ? text : 'auto',
  };
}

String workflowRenderModeLabel(String mode) {
  return switch (normalizeWorkflowRenderMode(mode)) {
    'paragraph' => '段落',
    'markdown' => 'Markdown',
    'gallery' => 'Gallery',
    'links' => '链接列表',
    'attachment_list' => '附件列表',
    'table' => '表格',
    'transcript' => '转写区块',
    'ocr' => 'OCR 区块',
    _ => '自动',
  };
}

class _ApiTestResultPanel extends StatelessWidget {
  const _ApiTestResultPanel({
    required this.result,
    this.onApplySuggestedFields,
  });

  final ApiTestResult result;
  final VoidCallback? onApplySuggestedFields;

  @override
  Widget build(BuildContext context) {
    final statusColor = result.ok ? _sage : _rust;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F5EE),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: statusColor.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('测试结果', style: TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(
                result.ok ? Symbols.check_circle : Symbols.error,
                color: statusColor,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  result.message,
                  style: TextStyle(
                    color: statusColor,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          if (result.mapped.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '识别字段',
                    style: TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => _showWorkflowMarkdownPreview(context),
                  icon: const Icon(Symbols.preview),
                  label: const Text('预览 Markdown'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final entry in result.mapped.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 82,
                      child: Text(
                        entry.key,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        entry.value,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          if (result.suggestedFields.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '字段路径建议',
                    style: TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
                if (onApplySuggestedFields != null)
                  OutlinedButton.icon(
                    onPressed: onApplySuggestedFields,
                    icon: const Icon(Symbols.done_all),
                    label: const Text('应用到字段映射'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in result.suggestedFields.entries)
                  Chip(
                    label: Text('${entry.key} -> ${entry.value}'),
                    backgroundColor: const Color(0xFFECEFEC),
                  ),
              ],
            ),
          ],
          if (result.previewJson.isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '原始返回预览',
                    style: TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 260),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _ink,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  result.previewJson,
                  style: const TextStyle(
                    color: Color(0xFFEDE9DF),
                    fontFamily: 'monospace',
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _showWorkflowMarkdownPreview(BuildContext context) {
    final markdown = workflowPreviewMarkdownFromMapped(result.mapped);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _paper2,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        maxChildSize: 0.92,
        minChildSize: 0.38,
        builder: (context, controller) => Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Symbols.preview, color: _sage),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Markdown 预览',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Symbols.close),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(child: Markdown(data: markdown, selectable: true)),
            ],
          ),
        ),
      ),
    );
  }
}

class _RequestDesignerCollapsedSummary extends StatelessWidget {
  const _RequestDesignerCollapsedSummary({
    required this.draft,
    required this.onOpen,
  });

  final ApiWorkflowDraft draft;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F5EE),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _sage.withValues(alpha: 0.28)),
      ),
      child: Row(
        children: [
          const Icon(Symbols.tune, color: _sage),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  requestDesignerSummary(draft),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
                Text(
                  draft.endpoint.trim().isEmpty
                      ? 'Endpoint 待填写'
                      : draft.endpoint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFF667067)),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(
            onPressed: onOpen,
            icon: const Icon(Symbols.open_in_full),
            label: const Text('编辑请求'),
          ),
        ],
      ),
    );
  }
}

class _WorkflowVariableChips extends StatelessWidget {
  const _WorkflowVariableChips({
    required this.label,
    required this.controller,
    required this.onChanged,
  });

  final String label;
  final TextEditingController controller;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF667067),
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
        for (final token in workflowVariableTokens.take(10))
          ActionChip(
            label: Text(token),
            visualDensity: VisualDensity.compact,
            onPressed: () {
              insertWorkflowToken(controller, token);
              onChanged();
            },
          ),
      ],
    );
  }
}

class _WorkflowCreationRequestPanel extends StatelessWidget {
  const _WorkflowCreationRequestPanel({
    required this.draft,
    required this.methodController,
    required this.endpointController,
    required this.successRuleController,
    required this.inputKindsController,
    required this.onImportCurl,
    required this.onChanged,
  });

  final ApiWorkflowDraft draft;
  final TextEditingController methodController;
  final TextEditingController endpointController;
  final TextEditingController successRuleController;
  final TextEditingController inputKindsController;
  final VoidCallback onImportCurl;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F5EE),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _sage.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Symbols.route, color: _sage),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${draft.name} · 请求确认',
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
              OutlinedButton.icon(
                onPressed: onImportCurl,
                icon: const Icon(Symbols.terminal),
                label: const Text('导入 cURL'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const _InlineNotice(
            icon: Symbols.info,
            color: _sage,
            text: '创建阶段只确认核心请求信息。Header、Query、Body、超时、重试等完整配置会在保存后的编辑页高级模式里维护。',
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: normalizedWorkflowMethod(methodController.text),
            decoration: const InputDecoration(
              labelText: 'HTTP Method',
              prefixIcon: Icon(Symbols.http),
            ),
            items: const [
              DropdownMenuItem(value: 'GET', child: Text('GET')),
              DropdownMenuItem(value: 'POST', child: Text('POST')),
              DropdownMenuItem(value: 'PUT', child: Text('PUT')),
              DropdownMenuItem(value: 'PATCH', child: Text('PATCH')),
              DropdownMenuItem(value: 'DELETE', child: Text('DELETE')),
            ],
            onChanged: (value) {
              methodController.text = value ?? 'GET';
              onChanged();
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: endpointController,
            onChanged: (_) => onChanged(),
            decoration: const InputDecoration(
              labelText: 'API 地址',
              hintText:
                  'https://api.example.com/extract 或 https://.../{url_encoded}',
              prefixIcon: Icon(Symbols.api),
            ),
          ),
          const SizedBox(height: 8),
          _WorkflowVariableChips(
            label: '插入变量到 API 地址',
            controller: endpointController,
            onChanged: onChanged,
          ),
          const SizedBox(height: 10),
          TextField(
            controller: inputKindsController,
            onChanged: (_) => onChanged(),
            decoration: const InputDecoration(
              labelText: '适用输入类型',
              hintText: 'link, image, audio, video, pdf, document, spreadsheet',
              prefixIcon: Icon(Symbols.input),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: successRuleController,
            onChanged: (_) => onChanged(),
            decoration: const InputDecoration(
              labelText: '成功规则',
              hintText: 'response.code == 200 / HTTP 2xx && exists(data.title)',
              prefixIcon: Icon(Symbols.rule),
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkflowDraftPanel extends StatelessWidget {
  const _WorkflowDraftPanel({
    required this.draft,
    required this.methodController,
    required this.endpointController,
    required this.successRuleController,
    required this.headersController,
    required this.queryController,
    required this.bodyController,
    required this.timeoutController,
    required this.retryController,
    required this.inputKindsController,
    required this.fieldControllers,
    required this.onImportCurl,
    required this.onChanged,
  });

  final ApiWorkflowDraft draft;
  final TextEditingController methodController;
  final TextEditingController endpointController;
  final TextEditingController successRuleController;
  final TextEditingController headersController;
  final TextEditingController queryController;
  final TextEditingController bodyController;
  final TextEditingController timeoutController;
  final TextEditingController retryController;
  final TextEditingController inputKindsController;
  final Map<String, TextEditingController> fieldControllers;
  final VoidCallback onImportCurl;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    const fieldLabels = {
      'title': '标题',
      'content': '正文',
      'author': '作者',
      'source_url': '来源链接',
      'images': '图片',
      'video': '视频',
      'audio': '音频',
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F5EE),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _sage.withValues(alpha: 0.28)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Symbols.check_circle, color: _sage),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${draft.name} · ${draft.method}',
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
              OutlinedButton.icon(
                onPressed: onImportCurl,
                icon: const Icon(Symbols.terminal),
                label: const Text('导入 cURL'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text('基础请求', style: TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: normalizedWorkflowMethod(methodController.text),
            decoration: const InputDecoration(
              labelText: 'HTTP Method',
              prefixIcon: Icon(Symbols.http),
            ),
            items: const [
              DropdownMenuItem(value: 'GET', child: Text('GET')),
              DropdownMenuItem(value: 'POST', child: Text('POST')),
              DropdownMenuItem(value: 'PUT', child: Text('PUT')),
              DropdownMenuItem(value: 'PATCH', child: Text('PATCH')),
              DropdownMenuItem(value: 'DELETE', child: Text('DELETE')),
            ],
            onChanged: (value) {
              methodController.text = value ?? 'GET';
              onChanged();
            },
          ),
          const SizedBox(height: 10),
          TextField(
            controller: endpointController,
            onChanged: (_) => onChanged(),
            decoration: const InputDecoration(
              labelText: 'Endpoint',
              hintText:
                  'https://api.example.com/extract 或 https://.../{url_encoded}',
              prefixIcon: Icon(Symbols.api),
            ),
          ),
          const SizedBox(height: 8),
          _WorkflowVariableChips(
            label: '插入变量到 Endpoint',
            controller: endpointController,
            onChanged: onChanged,
          ),
          const SizedBox(height: 10),
          TextField(
            controller: inputKindsController,
            onChanged: (_) => onChanged(),
            decoration: const InputDecoration(
              labelText: '适用输入类型',
              hintText: 'link, image, audio, video, pdf, document, spreadsheet',
              prefixIcon: Icon(Symbols.input),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: successRuleController,
            onChanged: (_) => onChanged(),
            decoration: const InputDecoration(
              labelText: '成功规则',
              hintText: 'response.code == 200 / HTTP 2xx && exists(data.title)',
              prefixIcon: Icon(Symbols.rule),
            ),
          ),
          const SizedBox(height: 12),
          _WorkflowRequestSection(
            title: '发送 URL 参数',
            icon: Symbols.link,
            children: [
              TextField(
                controller: queryController,
                onChanged: (_) => onChanged(),
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  alignLabelWithHint: true,
                  labelText: 'Query 参数',
                  hintText:
                      'url={url}\nurl={url_apihz}\nfile={attachment_url}\nid=xxx',
                  prefixIcon: Icon(Symbols.link),
                ),
                style: const TextStyle(fontFamily: 'Menlo', fontSize: 13),
              ),
              const SizedBox(height: 8),
              _WorkflowVariableChips(
                label: '插入变量到 Query',
                controller: queryController,
                onChanged: onChanged,
              ),
            ],
          ),
          _WorkflowRequestSection(
            title: '发送请求头',
            icon: Symbols.key,
            children: [
              TextField(
                controller: headersController,
                onChanged: (_) => onChanged(),
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  alignLabelWithHint: true,
                  labelText: 'Headers',
                  hintText:
                      'Authorization: Bearer xxx\nContent-Type: application/json',
                  prefixIcon: Icon(Symbols.key),
                ),
                style: const TextStyle(fontFamily: 'Menlo', fontSize: 13),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      headersController.text = upsertWorkflowHeaderText(
                        text: headersController.text,
                        name: 'Authorization',
                        value: 'Bearer paste-token-here',
                      );
                      onChanged();
                    },
                    icon: const Icon(Symbols.key),
                    label: const Text('Bearer Token'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      headersController.text = upsertWorkflowHeaderText(
                        text: headersController.text,
                        name: 'x-api-key',
                        value: 'paste-api-key-here',
                      );
                      onChanged();
                    },
                    icon: const Icon(Symbols.password),
                    label: const Text('API Key Header'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      headersController.text = upsertWorkflowHeaderText(
                        text: headersController.text,
                        name: 'Authorization',
                        value: 'Basic base64-credentials-here',
                      );
                      onChanged();
                    },
                    icon: const Icon(Symbols.lock),
                    label: const Text('Basic Auth'),
                  ),
                ],
              ),
            ],
          ),
          _WorkflowRequestSection(
            title: '发送请求体',
            icon: Symbols.data_object,
            children: [
              TextField(
                controller: bodyController,
                onChanged: (_) => onChanged(),
                minLines: 3,
                maxLines: 8,
                decoration: const InputDecoration(
                  alignLabelWithHint: true,
                  labelText: 'Body 模板',
                  hintText:
                      '{"url":"{url}","file":"{attachment_url}","name":"{file_name}"}',
                  prefixIcon: Icon(Symbols.data_object),
                ),
                style: const TextStyle(fontFamily: 'Menlo', fontSize: 13),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      bodyController.text =
                          '{"url":"{url}","attachment":"{attachment_url}","file_name":"{file_name}"}';
                      onChanged();
                    },
                    icon: const Icon(Symbols.data_object),
                    label: const Text('JSON Body'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      bodyController.text =
                          'url={url_encoded}&attachment={attachment_url_encoded}&file_name={file_name_encoded}';
                      onChanged();
                    },
                    icon: const Icon(Symbols.dynamic_form),
                    label: const Text('Form Body'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _WorkflowVariableChips(
                label: '插入变量到 Body',
                controller: bodyController,
                onChanged: onChanged,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              SizedBox(
                width: 180,
                child: TextField(
                  controller: timeoutController,
                  onChanged: (_) => onChanged(),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '超时秒数',
                    hintText: '18',
                    prefixIcon: Icon(Symbols.timer),
                  ),
                ),
              ),
              SizedBox(
                width: 180,
                child: TextField(
                  controller: retryController,
                  onChanged: (_) => onChanged(),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: '失败重试',
                    hintText: '0',
                    prefixIcon: Icon(Symbols.replay),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _WorkflowRequestSection(
            title: '返回字段路径（高级）',
            icon: Symbols.account_tree,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final narrow = constraints.maxWidth < 700;
                  final itemWidth = narrow
                      ? constraints.maxWidth
                      : (constraints.maxWidth - 10) / 2;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (final entry in fieldLabels.entries)
                        SizedBox(
                          width: itemWidth,
                          child: TextField(
                            controller: fieldControllers[entry.key],
                            onChanged: (_) => onChanged(),
                            decoration: InputDecoration(
                              labelText: '${entry.value}字段路径',
                              hintText: entry.key == 'images'
                                  ? 'data.images[].urlDefault'
                                  : 'data.${entry.key}',
                              prefixIcon: const Icon(Symbols.account_tree),
                            ),
                            style: const TextStyle(
                              fontFamily: 'Menlo',
                              fontSize: 13,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text('配置预览', style: TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 260),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _ink,
              borderRadius: BorderRadius.circular(8),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                draft.prettyJson(),
                style: const TextStyle(
                  color: Color(0xFFEDE9DF),
                  fontFamily: 'Menlo',
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WorkflowRequestSection extends StatelessWidget {
  const _WorkflowRequestSection({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: _paper2,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _line),
      ),
      child: ExpansionTile(
        initiallyExpanded: false,
        leading: Icon(icon, color: _sage),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
        tilePadding: const EdgeInsets.symmetric(horizontal: 12),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        children: children,
      ),
    );
  }
}

class _InlineNotice extends StatelessWidget {
  const _InlineNotice({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.24)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: color, fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );
  }
}

class _ServiceCapabilityPanel extends StatelessWidget {
  const _ServiceCapabilityPanel();

  @override
  Widget build(BuildContext context) {
    const rows = [
      (
        icon: Symbols.travel_explore,
        title: '平台剪藏',
        body: '内置小红书/APIHz、公众号 HTML 抽取和通用网页兜底；普通剪藏不再读取 Legacy 工作流。',
      ),
      (
        icon: Symbols.image_search,
        title: '图片 OCR',
        body: '复用 AI Provider 的 OpenAI-compatible 多模态接口，识别结果写入正文 OCR 区块。',
      ),
      (
        icon: Symbols.graphic_eq,
        title: '语音转文字',
        body: '未配置转写服务时只保留附件并提示，不静默调用 API 或写入转写正文。',
      ),
      (
        icon: Symbols.auto_awesome,
        title: 'AI 整理',
        body: '复用 AI Provider 自动生成摘要、标签、分类和标题优化。',
      ),
      (
        icon: Symbols.cloud_upload,
        title: 'S3 附件存储',
        body: '非文字附件仍优先上传到 S3；失败时保留本地附件链接并记录提示。',
      ),
      (
        icon: Symbols.description,
        title: '文档解析',
        body: 'PDF、Word、Excel、Markdown、TXT 使用本地解析能力进入 Markdown 管线。',
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          '服务能力',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
        ),
        const SizedBox(height: 8),
        const Text(
          'mdAll 会自动识别链接、图片、音频、视频和文档，并路由到内部能力模块；旧 API 工作流仅在调试区可查看。',
          style: TextStyle(color: Color(0xFF667067), height: 1.45),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final row in rows)
              SizedBox(
                width: 300,
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _paper2,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _line),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(row.icon, color: _sage, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              row.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              row.body,
                              style: const TextStyle(
                                color: Color(0xFF667067),
                                height: 1.4,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _ApiDashDebugPanel extends StatefulWidget {
  const _ApiDashDebugPanel({required this.vaultPath});

  final String vaultPath;

  @override
  State<_ApiDashDebugPanel> createState() => _ApiDashDebugPanelState();
}

class _ApiDashDebugPanelState extends State<_ApiDashDebugPanel> {
  final TextEditingController _curlController = TextEditingController();
  final TextEditingController _urlController = TextEditingController();
  final TextEditingController _headersController = TextEditingController();
  final TextEditingController _queryController = TextEditingController();
  final TextEditingController _bodyController = TextEditingController();
  final TextEditingController _responseController = TextEditingController();
  String _method = 'GET';
  int? _statusCode;
  Duration? _duration;
  String? _error;
  bool _sending = false;

  @override
  void dispose() {
    _curlController.dispose();
    _urlController.dispose();
    _headersController.dispose();
    _queryController.dispose();
    _bodyController.dispose();
    _responseController.dispose();
    super.dispose();
  }

  void _importCurl() {
    final curl = Curl.tryParse(_curlController.text.trim());
    if (curl == null) {
      showMdAllToast(context, 'cURL 解析失败');
      return;
    }
    setState(() {
      _method = curl.method.toUpperCase();
      _urlController.text = curl.uri.replace(query: '').toString();
      _queryController.text = curl.uri.queryParameters.entries
          .map((entry) => '${entry.key}=${entry.value}')
          .join('\n');
      _headersController.text = (curl.headers ?? const {}).entries
          .map((entry) => '${entry.key}: ${entry.value}')
          .join('\n');
      _bodyController.text = curl.data ?? '';
      _formatBodyJson();
    });
    showMdAllToast(context, '已导入 cURL');
  }

  Future<void> _send() async {
    final url = _urlController.text.trim();
    if (url.isEmpty) {
      showMdAllToast(context, '请输入请求 URL');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
      _statusCode = null;
      _duration = null;
    });
    try {
      final request = bn.HttpRequestModel(
        method: _httpVerb(_method),
        url: url,
        headers: _rowsToNameValues(_headersController.text),
        params: _rowsToNameValues(_queryController.text),
        isHeaderEnabledList: List<bool>.filled(
          _rowsToNameValues(_headersController.text).length,
          true,
        ),
        isParamEnabledList: List<bool>.filled(
          _rowsToNameValues(_queryController.text).length,
          true,
        ),
        bodyContentType: _bodyLooksJson(_bodyController.text)
            ? bn.ContentType.json
            : bn.ContentType.text,
        body: _bodyController.text.trim().isEmpty
            ? null
            : _bodyController.text.trim(),
      );
      final (response, duration, error) = await bn.sendHttpRequestV1(
        const Uuid().v4(),
        bn.APIType.rest,
        request,
      );
      if (!mounted) return;
      setState(() {
        _duration = duration;
        _error = error;
        _statusCode = response?.statusCode;
        _responseController.text = response == null
            ? (error ?? '没有响应')
            : utf8.decode(response.bodyBytes, allowMalformed: true);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _copyCurl() async {
    final curl = _debugCurl();
    await Clipboard.setData(ClipboardData(text: curl));
    if (mounted) showMdAllToast(context, 'cURL 已复制');
  }

  Future<void> _copyResponse() async {
    await Clipboard.setData(ClipboardData(text: _responseController.text));
    if (mounted) showMdAllToast(context, '响应已复制');
  }

  Future<void> _saveSample() async {
    final root = widget.vaultPath.trim();
    if (root.isEmpty) {
      showMdAllToast(context, 'Vault 尚未初始化，无法保存样例');
      return;
    }
    final file = uniqueFileCandidate(
      File(
        p.join(
          root,
          'Logs',
          'apidash-debug-${DateFormat('yyyyMMdd-HHmmss').format(DateTime.now())}.json',
        ),
      ),
    );
    await file.parent.create(recursive: true);
    await file.writeAsString(
      const JsonEncoder.withIndent('  ').convert({
        'method': _method,
        'url': _urlController.text.trim(),
        'headers': _headersController.text,
        'query': _queryController.text,
        'body': _bodyController.text,
        'status_code': _statusCode,
        'duration_ms': _duration?.inMilliseconds,
        'error': _error,
        'response': _responseController.text,
        'created_at': DateTime.now().toIso8601String(),
      }),
    );
    if (mounted) showMdAllToast(context, '调试样例已保存');
  }

  @override
  Widget build(BuildContext context) {
    final decodedResponse = _tryDecodeJson(_responseController.text);
    return Container(
      key: const ValueKey('api-dash-debug-panel'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _paper2,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Symbols.api, color: _sage),
              SizedBox(width: 8),
              Text(
                '服务调试 API Dash',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _curlController,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: 'cURL 导入',
              hintText: 'curl -X POST https://example.com/v1/chat/completions ...',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: _importCurl,
                icon: const Icon(Symbols.input),
                label: const Text('导入 cURL'),
              ),
              OutlinedButton.icon(
                onPressed: _copyCurl,
                icon: const Icon(Symbols.content_copy),
                label: const Text('复制 cURL'),
              ),
              OutlinedButton.icon(
                onPressed: _copyResponse,
                icon: const Icon(Symbols.copy_all),
                label: const Text('复制响应'),
              ),
              OutlinedButton.icon(
                onPressed: _saveSample,
                icon: const Icon(Symbols.save),
                label: const Text('保存调试样例'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              SizedBox(
                width: 120,
                child: DropdownButtonFormField<String>(
                  initialValue: _method,
                  decoration: const InputDecoration(
                    labelText: 'Method',
                    border: OutlineInputBorder(),
                  ),
                  items: const ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD']
                      .map(
                        (method) => DropdownMenuItem(
                          value: method,
                          child: Text(method),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => _method = value ?? 'GET'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _urlController,
                  decoration: const InputDecoration(
                    labelText: 'URL',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Header / Query'),
            children: [
              TextField(
                controller: _headersController,
                minLines: 3,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'Headers，每行 name: value',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _queryController,
                minLines: 2,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Query，每行 key=value',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _bodyController,
            minLines: 6,
            maxLines: 12,
            decoration: const InputDecoration(
              labelText: 'JSON / Text Body',
              border: OutlineInputBorder(),
            ),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _formatBodyJson,
              icon: const Icon(Symbols.data_object),
              label: const Text('格式化 JSON Body'),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _sending ? null : _send,
            icon: _sending
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Symbols.send),
            label: Text(_sending ? '发送中...' : '发送请求'),
          ),
          const SizedBox(height: 10),
          if (_statusCode != null || _error != null)
            _InlineNotice(
              icon: _error == null ? Symbols.check_circle : Symbols.error,
              color: _error == null ? _sage : const Color(0xFFB84A3A),
              text:
                  '状态：${_statusCode ?? '-'} · 耗时：${_duration?.inMilliseconds ?? '-'}ms${_error == null ? '' : ' · $_error'}',
            ),
          const SizedBox(height: 10),
          TextField(
            controller: _responseController,
            minLines: 6,
            maxLines: 10,
            readOnly: true,
            decoration: const InputDecoration(
              labelText: 'Raw Response',
              border: OutlineInputBorder(),
            ),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
          if (decodedResponse != null) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 280,
              child: _JsonExplorerBox(jsonObject: decodedResponse),
            ),
          ],
        ],
      ),
    );
  }

  String _debugCurl() {
    final buffer = StringBuffer("curl -X $_method '${_urlWithQuery()}'");
    for (final entry in _parseRows(_headersController.text).entries) {
      buffer.write(" \\\n  -H '${entry.key}: ${entry.value}'");
    }
    final body = _bodyController.text.trim();
    if (body.isNotEmpty) buffer.write(" \\\n  --data '$body'");
    return buffer.toString();
  }

  void _formatBodyJson() {
    final decoded = _tryDecodeJson(_bodyController.text);
    if (decoded == null) return;
    _bodyController.text = const JsonEncoder.withIndent('  ').convert(decoded);
  }

  String _urlWithQuery() {
    final uri = Uri.tryParse(_urlController.text.trim());
    if (uri == null) return _urlController.text.trim();
    final query = _parseRows(_queryController.text);
    return uri.replace(queryParameters: {...uri.queryParameters, ...query}).toString();
  }
}

class _JsonExplorerBox extends StatefulWidget {
  const _JsonExplorerBox({required this.jsonObject});

  final dynamic jsonObject;

  @override
  State<_JsonExplorerBox> createState() => _JsonExplorerBoxState();
}

class _JsonExplorerBoxState extends State<_JsonExplorerBox> {
  late final JsonExplorerStore _store;

  @override
  void initState() {
    super.initState();
    _store = JsonExplorerStore();
    unawaited(_store.buildNodes(widget.jsonObject, areAllCollapsed: true));
  }

  @override
  void didUpdateWidget(covariant _JsonExplorerBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!mapEquals(
      _asJsonMap(oldWidget.jsonObject),
      _asJsonMap(widget.jsonObject),
    )) {
      unawaited(_store.buildNodes(widget.jsonObject, areAllCollapsed: true));
    }
  }

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<JsonExplorerStore>.value(
      value: _store,
      child: Consumer<JsonExplorerStore>(
        builder: (context, store, _) => Container(
          decoration: BoxDecoration(
            border: Border.all(color: _line),
            borderRadius: BorderRadius.circular(8),
          ),
          child: JsonExplorer(nodes: store.displayNodes),
        ),
      ),
    );
  }
}

Map<String, dynamic> _asJsonMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.map((key, value) => MapEntry('$key', value));
  return {'value': value};
}

dynamic _tryDecodeJson(String text) {
  try {
    if (text.trim().isEmpty) return null;
    return jsonDecode(text);
  } catch (_) {
    return null;
  }
}

bool _bodyLooksJson(String text) => _tryDecodeJson(text) != null;

bn.HTTPVerb _httpVerb(String method) {
  return switch (method.toUpperCase()) {
    'HEAD' => bn.HTTPVerb.head,
    'POST' => bn.HTTPVerb.post,
    'PUT' => bn.HTTPVerb.put,
    'PATCH' => bn.HTTPVerb.patch,
    'DELETE' => bn.HTTPVerb.delete,
    _ => bn.HTTPVerb.get,
  };
}

List<bn.NameValueModel> _rowsToNameValues(String text) {
  return _parseRows(
    text,
  ).entries.map((entry) => bn.NameValueModel(name: entry.key, value: entry.value)).toList();
}

Map<String, String> _parseRows(String text) {
  final result = <String, String>{};
  for (final rawLine in text.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty) continue;
    final colon = line.indexOf(':');
    final equals = line.indexOf('=');
    final separator = colon >= 0 && (equals < 0 || colon < equals) ? colon : equals;
    if (separator <= 0) continue;
    final key = line.substring(0, separator).trim();
    final value = line.substring(separator + 1).trim();
    if (key.isNotEmpty) result[key] = value;
  }
  return result;
}

class _SettingsView extends StatefulWidget {
  const _SettingsView({
    required this.vaultPath,
    required this.permissionStatus,
    required this.backupStatus,
    required this.lastRemoteBackupUrl,
    required this.lastS3TestUrl,
    required this.lastS3TestMessage,
    required this.lastAiTestMessage,
    required this.saveStatus,
    required this.busy,
    required this.autoExtractImportedText,
    required this.autoOcrImages,
    required this.autoTranscribeAudio,
    required this.autoTranscribeVideo,
    required this.capturedMediaTextPolicy,
    required this.autoParseDocuments,
    required this.autoEnhanceWithAi,
    required this.apiIdController,
    required this.apiKeyController,
    required this.s3EndpointController,
    required this.s3BucketController,
    required this.s3AccessKeyController,
    required this.s3SecretKeyController,
    required this.s3RegionController,
    required this.s3PublicBaseController,
    required this.aiBaseUrlController,
    required this.aiModelController,
    required this.aiKeyController,
    required this.notePathPatternController,
    required this.onTestAi,
    required this.onTestS3,
    required this.onExportVault,
    required this.onBackupVaultToS3,
    required this.onImportVault,
    required this.onImportVaultFromUrl,
    required this.onChooseVault,
    required this.onOpenVault,
    required this.onOpenLatestBackup,
    required this.onCopyVaultPath,
    required this.onAutoExtractImportedTextChanged,
    required this.onAutoOcrImagesChanged,
    required this.onAutoTranscribeAudioChanged,
    required this.onAutoTranscribeVideoChanged,
    required this.onCapturedMediaTextPolicyChanged,
    required this.onAutoParseDocumentsChanged,
    required this.onAutoEnhanceWithAiChanged,
    required this.onRequestPermissions,
    required this.onOpenWorkflowSettings,
    required this.initialSection,
  });

  final String vaultPath;
  final String permissionStatus;
  final String backupStatus;
  final String? lastRemoteBackupUrl;
  final String? lastS3TestUrl;
  final String? lastS3TestMessage;
  final String? lastAiTestMessage;
  final String saveStatus;
  final bool busy;
  final bool autoExtractImportedText;
  final bool autoOcrImages;
  final bool autoTranscribeAudio;
  final bool autoTranscribeVideo;
  final CapturedMediaTextPolicy capturedMediaTextPolicy;
  final bool autoParseDocuments;
  final bool autoEnhanceWithAi;
  final TextEditingController apiIdController;
  final TextEditingController apiKeyController;
  final TextEditingController s3EndpointController;
  final TextEditingController s3BucketController;
  final TextEditingController s3AccessKeyController;
  final TextEditingController s3SecretKeyController;
  final TextEditingController s3RegionController;
  final TextEditingController s3PublicBaseController;
  final TextEditingController aiBaseUrlController;
  final TextEditingController aiModelController;
  final TextEditingController aiKeyController;
  final TextEditingController notePathPatternController;
  final VoidCallback onTestAi;
  final VoidCallback onTestS3;
  final VoidCallback onExportVault;
  final VoidCallback onBackupVaultToS3;
  final VoidCallback onImportVault;
  final VoidCallback onImportVaultFromUrl;
  final VoidCallback onChooseVault;
  final VoidCallback onOpenVault;
  final VoidCallback onOpenLatestBackup;
  final VoidCallback onCopyVaultPath;
  final ValueChanged<bool> onAutoExtractImportedTextChanged;
  final ValueChanged<bool> onAutoOcrImagesChanged;
  final ValueChanged<bool> onAutoTranscribeAudioChanged;
  final ValueChanged<bool> onAutoTranscribeVideoChanged;
  final ValueChanged<CapturedMediaTextPolicy> onCapturedMediaTextPolicyChanged;
  final ValueChanged<bool> onAutoParseDocumentsChanged;
  final ValueChanged<bool> onAutoEnhanceWithAiChanged;
  final VoidCallback onRequestPermissions;
  final VoidCallback onOpenWorkflowSettings;
  final SettingsSection initialSection;

  @override
  State<_SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<_SettingsView> {
  late final ValueNotifier<SettingsSection> selectedSettingsSection;
  late final Map<SettingsSection, GlobalKey> sectionKeys;

  String get vaultPath => widget.vaultPath;
  String get permissionStatus => widget.permissionStatus;
  String get backupStatus => widget.backupStatus;
  String? get lastRemoteBackupUrl => widget.lastRemoteBackupUrl;
  String? get lastS3TestUrl => widget.lastS3TestUrl;
  String? get lastS3TestMessage => widget.lastS3TestMessage;
  String? get lastAiTestMessage => widget.lastAiTestMessage;
  String get saveStatus => widget.saveStatus;
  bool get busy => widget.busy;
  bool get autoExtractImportedText => widget.autoExtractImportedText;
  bool get autoOcrImages => widget.autoOcrImages;
  bool get autoTranscribeAudio => widget.autoTranscribeAudio;
  bool get autoTranscribeVideo => widget.autoTranscribeVideo;
  CapturedMediaTextPolicy get capturedMediaTextPolicy =>
      widget.capturedMediaTextPolicy;
  bool get autoParseDocuments => widget.autoParseDocuments;
  bool get autoEnhanceWithAi => widget.autoEnhanceWithAi;
  TextEditingController get apiIdController => widget.apiIdController;
  TextEditingController get apiKeyController => widget.apiKeyController;
  TextEditingController get s3EndpointController => widget.s3EndpointController;
  TextEditingController get s3BucketController => widget.s3BucketController;
  TextEditingController get s3AccessKeyController =>
      widget.s3AccessKeyController;
  TextEditingController get s3SecretKeyController =>
      widget.s3SecretKeyController;
  TextEditingController get s3RegionController => widget.s3RegionController;
  TextEditingController get s3PublicBaseController =>
      widget.s3PublicBaseController;
  TextEditingController get aiBaseUrlController => widget.aiBaseUrlController;
  TextEditingController get aiModelController => widget.aiModelController;
  TextEditingController get aiKeyController => widget.aiKeyController;
  TextEditingController get notePathPatternController =>
      widget.notePathPatternController;
  VoidCallback get onTestAi => widget.onTestAi;
  VoidCallback get onTestS3 => widget.onTestS3;
  VoidCallback get onExportVault => widget.onExportVault;
  VoidCallback get onBackupVaultToS3 => widget.onBackupVaultToS3;
  VoidCallback get onImportVault => widget.onImportVault;
  VoidCallback get onImportVaultFromUrl => widget.onImportVaultFromUrl;
  VoidCallback get onChooseVault => widget.onChooseVault;
  VoidCallback get onOpenVault => widget.onOpenVault;
  VoidCallback get onOpenLatestBackup => widget.onOpenLatestBackup;
  VoidCallback get onCopyVaultPath => widget.onCopyVaultPath;
  ValueChanged<bool> get onAutoExtractImportedTextChanged =>
      widget.onAutoExtractImportedTextChanged;
  ValueChanged<bool> get onAutoOcrImagesChanged =>
      widget.onAutoOcrImagesChanged;
  ValueChanged<bool> get onAutoTranscribeAudioChanged =>
      widget.onAutoTranscribeAudioChanged;
  ValueChanged<bool> get onAutoTranscribeVideoChanged =>
      widget.onAutoTranscribeVideoChanged;
  ValueChanged<CapturedMediaTextPolicy> get onCapturedMediaTextPolicyChanged =>
      widget.onCapturedMediaTextPolicyChanged;
  ValueChanged<bool> get onAutoParseDocumentsChanged =>
      widget.onAutoParseDocumentsChanged;
  ValueChanged<bool> get onAutoEnhanceWithAiChanged =>
      widget.onAutoEnhanceWithAiChanged;
  VoidCallback get onRequestPermissions => widget.onRequestPermissions;

  @override
  void initState() {
    super.initState();
    selectedSettingsSection = ValueNotifier(widget.initialSection);
    sectionKeys = {
      for (final section in SettingsSection.values) section: GlobalKey(),
    };
    _scheduleInitialSectionScroll();
  }

  @override
  void didUpdateWidget(covariant _SettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSection != widget.initialSection) {
      selectedSettingsSection.value = widget.initialSection;
      _scheduleInitialSectionScroll();
    }
  }

  @override
  void dispose() {
    selectedSettingsSection.dispose();
    super.dispose();
  }

  void _scheduleInitialSectionScroll() {
    if (widget.initialSection == SettingsSection.vault) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      scrollToSection(widget.initialSection);
    });
  }

  void showComingSoon(SettingsSection section) {
    final label = settingsSectionLabel(section);
    showMdAllToast(context, '$label 敬请期待', icon: Symbols.hourglass);
  }

  void scrollToSection(SettingsSection section) {
    if (section == SettingsSection.sync) {
      showComingSoon(section);
      return;
    }
    selectedSettingsSection.value = section;
    final targetContext = sectionKeys[section]?.currentContext;
    if (targetContext == null) {
      showComingSoon(section);
      return;
    }
    Scrollable.ensureVisible(
      targetContext,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: 0.04,
    );
  }

  @override
  Widget build(BuildContext context) {
    final settingsList = ListView(
      key: const ValueKey('settings'),
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
      children: [
        const _SectionHeading(
          title: '设置',
          subtitle: '密钥保存在本机配置存储中，不写入 Markdown 或日志。',
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _InlineNotice(
            icon: saveStatus.contains('失败')
                ? Symbols.error
                : saveStatus.contains('正在')
                ? Symbols.sync
                : Symbols.check_circle,
            color: saveStatus.contains('失败') ? const Color(0xFFB84A3A) : _sage,
            text: saveStatus,
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KeyedSubtree(
                  key: sectionKeys[SettingsSection.vault],
                  child: const Text(
                    'Vault',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(height: 8),
                SelectableText(vaultPath),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Symbols.history, color: _sage, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        backupStatus,
                        style: const TextStyle(
                          color: Color(0xFF667067),
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
                if (lastRemoteBackupUrl != null &&
                    lastRemoteBackupUrl!.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF6F4EC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: _line),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Symbols.cloud_done, color: _sage, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SelectableText(
                            '最近远程备份：$lastRemoteBackupUrl',
                            style: const TextStyle(
                              color: Color(0xFF667067),
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                KeyedSubtree(
                  key: sectionKeys[SettingsSection.importExport],
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: _ink),
                        onPressed: onChooseVault,
                        icon: const Icon(Symbols.folder_managed),
                        label: const Text('选择 Vault 文件夹'),
                      ),
                      OutlinedButton.icon(
                        onPressed: onOpenVault,
                        icon: const Icon(Symbols.folder_open),
                        label: Text(
                          Platform.isMacOS ? '在 Finder 打开' : '复制 Vault 路径',
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: onCopyVaultPath,
                        icon: const Icon(Symbols.content_copy),
                        label: const Text('复制路径'),
                      ),
                      OutlinedButton.icon(
                        onPressed: onExportVault,
                        icon: const Icon(Symbols.archive),
                        label: const Text('导出 Vault 备份'),
                      ),
                      OutlinedButton.icon(
                        onPressed: onBackupVaultToS3,
                        icon: const Icon(Symbols.cloud_upload),
                        label: const Text('备份到 S3'),
                      ),
                      OutlinedButton.icon(
                        onPressed: onOpenLatestBackup,
                        icon: const Icon(Symbols.folder_zip),
                        label: const Text('定位备份'),
                      ),
                      OutlinedButton.icon(
                        onPressed: onImportVault,
                        icon: const Icon(Symbols.unarchive),
                        label: const Text('导入 Vault 备份'),
                      ),
                      OutlinedButton.icon(
                        onPressed: onImportVaultFromUrl,
                        icon: const Icon(Symbols.cloud_download),
                        label: const Text('从链接导入'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: notePathPatternController,
                  decoration: const InputDecoration(
                    labelText: '保存路径规则',
                    hintText: defaultNotePathPattern,
                    prefixIcon: Icon(Symbols.account_tree),
                    helperText:
                        '可用：{folder} {date} {year} {month} {day} {platform} {type} {first_tag} {title}',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 18),
                KeyedSubtree(
                  key: sectionKeys[SettingsSection.privacy],
                  child: const Text(
                    '权限与连通性',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF6F4EC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: _line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Symbols.privacy_tip, color: _sage),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              permissionStatus,
                              style: const TextStyle(height: 1.45),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '会提前请求录音和媒体读取权限；Vault 文件夹与导入文件仍通过系统选择器授权。',
                        style: TextStyle(
                          color: Color(0xFF667067),
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: onRequestPermissions,
                        icon: const Icon(Symbols.verified_user),
                        label: const Text('提前请求权限'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                KeyedSubtree(
                  key: sectionKeys[SettingsSection.workflow],
                  child: const _ServiceCapabilityPanel(),
                ),
                const SizedBox(height: 18),
                const Text(
                  '处理偏好',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: autoExtractImportedText,
                  onChanged: onAutoExtractImportedTextChanged,
                  secondary: const Icon(Symbols.plagiarism, color: _sage),
                  title: const Text(
                    '导入文件时自动抽取正文',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: const Text('关闭后仍会保存附件并上传 S3，只在 Markdown 中保留附件链接。'),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: SegmentedButton<CapturedMediaTextPolicy>(
                    segments: const [
                      ButtonSegment(
                        value: CapturedMediaTextPolicy.auto,
                        icon: Icon(Symbols.auto_mode),
                        label: Text('自动'),
                      ),
                      ButtonSegment(
                        value: CapturedMediaTextPolicy.ask,
                        icon: Icon(Symbols.rule_settings),
                        label: Text('每次询问'),
                      ),
                      ButtonSegment(
                        value: CapturedMediaTextPolicy.linksOnly,
                        icon: Icon(Symbols.link),
                        label: Text('仅附件'),
                      ),
                    ],
                    selected: {capturedMediaTextPolicy},
                    onSelectionChanged: (selection) =>
                        onCapturedMediaTextPolicyChanged(selection.first),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '网页/平台剪藏抓到图片、音频或视频时：${capturedMediaTextPolicyDescription(capturedMediaTextPolicy)}',
                  style: const TextStyle(
                    color: Color(0xFF667067),
                    height: 1.45,
                  ),
                ),
                AnimatedOpacity(
                  duration: const Duration(milliseconds: 180),
                  opacity: autoExtractImportedText ? 1 : 0.48,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Column(
                      children: [
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: autoOcrImages,
                          onChanged: autoExtractImportedText
                              ? onAutoOcrImagesChanged
                              : null,
                          secondary: const Icon(
                            Symbols.image_search,
                            color: _sage,
                          ),
                          title: const Text(
                            '图片 OCR',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: const Text(
                            '导入图片或拍照后，使用 AI Provider 多模态模型提取文字。',
                          ),
                        ),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: autoTranscribeAudio,
                          onChanged: autoExtractImportedText
                              ? onAutoTranscribeAudioChanged
                              : null,
                          secondary: const Icon(
                            Symbols.graphic_eq,
                            color: _sage,
                          ),
                          title: const Text(
                            '音频转写',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: const Text('导入录音或音频文件后，使用转写服务生成逐字稿。'),
                        ),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: autoTranscribeVideo,
                          onChanged: autoExtractImportedText
                              ? onAutoTranscribeVideoChanged
                              : null,
                          secondary: const Icon(Symbols.movie, color: _sage),
                          title: const Text(
                            '视频转写',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: const Text('导入视频后，使用转写服务生成正文。'),
                        ),
                        SwitchListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: autoParseDocuments,
                          onChanged: autoExtractImportedText
                              ? onAutoParseDocumentsChanged
                              : null,
                          secondary: const Icon(
                            Symbols.description,
                            color: _sage,
                          ),
                          title: const Text(
                            '文档、PDF、表格解析',
                            style: TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: const Text(
                            '导入 PDF、Word、Excel、Markdown、TXT 时抽取正文。',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: autoEnhanceWithAi,
                  onChanged: onAutoEnhanceWithAiChanged,
                  secondary: const Icon(Symbols.auto_awesome, color: _sage),
                  title: const Text(
                    '生成后自动 AI 整理',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: const Text(
                    '自动生成摘要、标签、分类和优化标题；关闭后仍可在编辑器里手动点击 AI 整理。',
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  '接口盒子 API',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: apiIdController,
                  decoration: const InputDecoration(
                    labelText: '开发者 ID',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: apiKeyController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: '开发者 KEY',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                _InlineNotice(
                  icon: saveStatus.contains('失败') || saveStatus.contains('不可用')
                      ? Symbols.error
                      : saveStatus.contains('正在')
                      ? Symbols.sync
                      : Symbols.lock,
                  color: saveStatus.contains('失败') || saveStatus.contains('不可用')
                      ? const Color(0xFFB84A3A)
                      : _sage,
                  text:
                      '接口盒子凭据会随设置自动保存到本机配置存储；当前状态：$saveStatus。它只用于内置小红书平台剪藏服务。',
                ),
                const SizedBox(height: 18),
                KeyedSubtree(
                  key: sectionKeys[SettingsSection.s3],
                  child: const Text(
                    'S3 兼容存储',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: s3EndpointController,
                  decoration: const InputDecoration(
                    labelText: 'Endpoint',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: s3BucketController,
                  decoration: const InputDecoration(
                    labelText: 'Bucket',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: s3AccessKeyController,
                  decoration: const InputDecoration(
                    labelText: 'Access Key',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: s3SecretKeyController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Secret Key',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: s3RegionController,
                  decoration: const InputDecoration(
                    labelText: 'Region（可选）',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: s3PublicBaseController,
                  decoration: const InputDecoration(
                    labelText: '公开访问 Base URL（可选）',
                    hintText: 'https://cdn.example.com/bucket',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (lastS3TestMessage != null &&
                    lastS3TestMessage!.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: lastS3TestMessage!.contains('未通过')
                          ? const Color(0xFFFFF3EF)
                          : const Color(0xFFF0F4EE),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: lastS3TestMessage!.contains('未通过')
                            ? const Color(0xFFB84A3A).withValues(alpha: 0.35)
                            : _sage.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          lastS3TestMessage!.contains('未通过')
                              ? Symbols.error
                              : lastS3TestUrl == null
                              ? Symbols.cloud_off
                              : Symbols.check_circle,
                          color: lastS3TestMessage!.contains('未通过')
                              ? const Color(0xFFB84A3A)
                              : _sage,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: SelectableText(
                            lastS3TestMessage!,
                            style: const TextStyle(height: 1.45),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                KeyedSubtree(
                  key: sectionKeys[SettingsSection.ai],
                  child: const Text(
                    'AI Provider',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: aiBaseUrlController,
                  decoration: const InputDecoration(
                    labelText: 'OpenAI-compatible Base URL',
                    hintText: 'https://example.com/v1',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: aiModelController,
                  decoration: const InputDecoration(
                    labelText: '模型名',
                    hintText: 'step-3.7-flash',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: aiKeyController,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'API Key',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (lastAiTestMessage != null &&
                    lastAiTestMessage!.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _InlineNotice(
                    icon: lastAiTestMessage!.contains('未通过')
                        ? Symbols.error
                        : lastAiTestMessage!.contains('本地兜底')
                        ? Symbols.offline_bolt
                        : Symbols.check_circle,
                    color: lastAiTestMessage!.contains('未通过')
                        ? const Color(0xFFB84A3A)
                        : _sage,
                    text: lastAiTestMessage!,
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    OutlinedButton.icon(
                      onPressed: busy ? null : onTestAi,
                      icon: const Icon(Symbols.network_check),
                      label: const Text('测试 AI'),
                    ),
                    OutlinedButton.icon(
                      onPressed: busy ? null : onTestS3,
                      icon: const Icon(Symbols.cloud_upload),
                      label: const Text('测试 S3'),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                KeyedSubtree(
                  key: sectionKeys[SettingsSection.logs],
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '调试与日志',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 8),
                      _InlineNotice(
                        icon: Symbols.science,
                        color: _sage,
                        text:
                            '服务调试 API Dash 面向高级排错；Legacy 工作流仅供查看、测试和导出，不参与普通剪藏/OCR 路由。',
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: widget.onOpenWorkflowSettings,
                        icon: const Icon(Symbols.history),
                        label: const Text('打开 Legacy 工作流调试'),
                      ),
                      const SizedBox(height: 14),
                      _ApiDashDebugPanel(vaultPath: vaultPath),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
    return LayoutBuilder(
      key: const ValueKey('settings'),
      builder: (context, constraints) {
        if (constraints.maxWidth < 900) return settingsList;
        return Row(
          children: [
            SizedBox(
              width: 220,
              child: ValueListenableBuilder<SettingsSection>(
                valueListenable: selectedSettingsSection,
                builder: (context, selected, _) => _SettingsSidebar(
                  selected: selected,
                  onSelect: scrollToSection,
                ),
              ),
            ),
            const VerticalDivider(width: 1),
            Expanded(child: settingsList),
          ],
        );
      },
    );
  }
}

String settingsSectionLabel(SettingsSection section) {
  switch (section) {
    case SettingsSection.vault:
      return 'Vault 配置';
    case SettingsSection.s3:
      return 'S3 存储';
    case SettingsSection.ai:
      return 'AI Provider';
    case SettingsSection.workflow:
      return '服务能力';
    case SettingsSection.privacy:
      return '隐私与权限';
    case SettingsSection.sync:
      return '同步设置';
    case SettingsSection.logs:
      return '调试与日志';
    case SettingsSection.importExport:
      return '导入导出';
  }
}

IconData settingsSectionIcon(SettingsSection section) {
  switch (section) {
    case SettingsSection.vault:
      return Symbols.folder;
    case SettingsSection.s3:
      return Symbols.cloud;
    case SettingsSection.ai:
      return Symbols.smart_toy;
    case SettingsSection.workflow:
      return Symbols.extension;
    case SettingsSection.privacy:
      return Symbols.security;
    case SettingsSection.sync:
      return Symbols.sync;
    case SettingsSection.logs:
      return Symbols.bug_report;
    case SettingsSection.importExport:
      return Symbols.archive;
  }
}

class _SettingsSidebar extends StatelessWidget {
  const _SettingsSidebar({required this.selected, required this.onSelect});

  final SettingsSection selected;
  final ValueChanged<SettingsSection> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: _paper2,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 16),
        children: [
          const Text(
            '设置',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 16),
          for (final section in SettingsSection.values)
            _SettingsSidebarItem(
              icon: settingsSectionIcon(section),
              label: settingsSectionLabel(section),
              active: selected == section,
              onTap: () => onSelect(section),
            ),
        ],
      ),
    );
  }
}

class _SettingsSidebarItem extends StatefulWidget {
  const _SettingsSidebarItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  State<_SettingsSidebarItem> createState() => _SettingsSidebarItemState();
}

class _SettingsSidebarItemState extends State<_SettingsSidebarItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(8),
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 80),
            height: 34,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: widget.active
                  ? _accentSoft
                  : (_hovered ? _surfaceHover : _paper2),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Row(
              children: [
                Icon(
                  widget.icon,
                  size: 18,
                  color: widget.active ? _sage : const Color(0xFF5C5C5C),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    widget.label,
                    style: TextStyle(
                      color: widget.active ? _sage : _ink,
                      fontWeight: widget.active
                          ? FontWeight.w900
                          : FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AdaptiveGlassCaptureDock extends StatefulWidget {
  const AdaptiveGlassCaptureDock({
    super.key,
    required this.wide,
    required this.collapsed,
    required this.isRecording,
    required this.onExpanded,
    required this.onRecord,
    required this.onCamera,
    required this.onUpload,
    required this.onInput,
    required this.onClipboard,
    required this.onClipWeb,
    required this.onSettings,
  });

  final bool wide;
  final bool collapsed;
  final bool isRecording;
  final VoidCallback onExpanded;
  final VoidCallback onRecord;
  final VoidCallback onCamera;
  final VoidCallback onUpload;
  final VoidCallback onInput;
  final VoidCallback onClipboard;
  final VoidCallback onClipWeb;
  final VoidCallback onSettings;

  @override
  State<AdaptiveGlassCaptureDock> createState() =>
      _AdaptiveGlassCaptureDockState();
}

class _AdaptiveGlassCaptureDockState extends State<AdaptiveGlassCaptureDock> {
  bool _narrowExpanded = false;

  void _run(VoidCallback callback) {
    if (!widget.wide) {
      setState(() => _narrowExpanded = false);
    }
    callback();
  }

  @override
  Widget build(BuildContext context) {
    return widget.wide ? _wideDock() : _narrowDock();
  }

  Widget _wideDock() {
    if (widget.collapsed) {
      return Positioned(
        right: 20,
        bottom: 16,
        child: _GlassRoundButton(
          icon: Symbols.add,
          label: '展开 Dock',
          onTap: widget.onExpanded,
        ),
      );
    }
    return Positioned(
      left: 0,
      right: 0,
      bottom: 16,
      child: IgnorePointer(
        ignoring: false,
        child: Center(
          child: _GlassDockSurface(
            borderRadius: 22,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: _dockButtons(horizontal: true),
            ),
          ),
        ),
      ),
    );
  }

  Widget _narrowDock() {
    return Positioned(
      right: 20,
      bottom: 20,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.bottomRight,
        children: [
          if (_narrowExpanded)
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => setState(() => _narrowExpanded = false),
              ),
            ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeOutCubic,
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.08),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: _narrowExpanded
                ? Padding(
                    key: const ValueKey('narrow-dock-expanded'),
                    padding: const EdgeInsets.only(bottom: 68),
                    child: _GlassDockSurface(
                      borderRadius: 22,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                      child: SizedBox(
                        width: 108,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: _dockButtons(horizontal: false),
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(key: ValueKey('narrow-dock-collapsed')),
          ),
          _GlassRoundButton(
            icon: _narrowExpanded ? Symbols.close : Symbols.add,
            label: _narrowExpanded ? '收起 Dock' : '展开 Dock',
            active: _narrowExpanded,
            onTap: () => setState(() => _narrowExpanded = !_narrowExpanded),
          ),
        ],
      ),
    );
  }

  List<Widget> _dockButtons({required bool horizontal}) {
    final items = <Widget>[
      GlassDockButton(
        icon: widget.isRecording ? Symbols.stop_circle : Symbols.mic,
        label: widget.isRecording ? '停止' : '录音',
        onTap: () => _run(widget.onRecord),
        active: widget.isRecording,
        horizontal: horizontal,
      ),
      GlassDockButton(
        icon: Symbols.upload_file,
        label: '上传',
        onTap: () => _run(widget.onUpload),
        horizontal: horizontal,
      ),
      GlassDockButton(
        icon: Symbols.link,
        label: '链接',
        onTap: () => _run(widget.onInput),
        horizontal: horizontal,
      ),
      GlassDockButton(
        icon: Symbols.content_paste,
        label: '剪贴板',
        onTap: () => _run(widget.onClipboard),
        active: true,
        showBadge: true,
        horizontal: horizontal,
      ),
      GlassDockButton(
        icon: Symbols.travel_explore,
        label: '剪藏',
        onTap: () => _run(widget.onClipWeb),
        horizontal: horizontal,
      ),
      GlassDockButton(
        icon: Symbols.photo_camera,
        label: '拍照',
        onTap: () => _run(widget.onCamera),
        horizontal: horizontal,
      ),
    ];
    final settings = GlassDockButton(
      icon: Symbols.settings,
      label: '设置',
      onTap: () => _run(widget.onSettings),
      horizontal: horizontal,
    );
    if (horizontal) {
      return [
        ...items,
        Container(
          width: 1,
          height: 28,
          margin: const EdgeInsets.symmetric(horizontal: 8),
          color: _line,
        ),
        settings,
      ];
    }
    return [
      ...items,
      Container(
        width: 28,
        height: 1,
        margin: const EdgeInsets.symmetric(vertical: 7),
        color: _line,
      ),
      settings,
    ];
  }
}

class _GlassDockSurface extends StatelessWidget {
  const _GlassDockSurface({
    required this.child,
    required this.borderRadius,
    required this.padding,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(color: Colors.white.withValues(alpha: 0.78)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.12),
                blurRadius: 34,
                offset: const Offset(0, 14),
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 0,
                spreadRadius: 1,
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

class _GlassRoundButton extends StatelessWidget {
  const _GlassRoundButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: _GlassDockSurface(
        borderRadius: 18,
        padding: EdgeInsets.zero,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(18),
            child: SizedBox(
              width: 56,
              height: 56,
              child: Icon(icon, size: 28, color: active ? _sage : _ink),
            ),
          ),
        ),
      ),
    );
  }
}

class GlassDockButton extends StatefulWidget {
  const GlassDockButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.showBadge = false,
    this.horizontal = true,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool showBadge;
  final bool horizontal;

  @override
  State<GlassDockButton> createState() => _GlassDockButtonState();
}

class _GlassDockButtonState extends State<GlassDockButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final buttonWidth = widget.horizontal ? 52.0 : 108.0;
    final icon = AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: widget.active
            ? _sage
            : (_hovered ? _accentSoft : Colors.transparent),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: widget.active
              ? _sage
              : (_hovered ? _sage : const Color(0xFFD9D9D4)),
          width: 1.4,
        ),
      ),
      child: Icon(
        widget.icon,
        size: 20,
        color: widget.active ? Colors.white : _sage,
      ),
    );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() {
        _hovered = false;
        _pressed = false;
      }),
      child: GestureDetector(
        onTap: widget.onTap,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        child: AnimatedScale(
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOutCubic,
          scale: _pressed ? 0.96 : 1,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              SizedBox(width: buttonWidth, height: 52),
              if (widget.horizontal)
                Align(alignment: Alignment.center, child: icon)
              else
                Positioned(
                  right: 8,
                  child: SizedBox(
                    width: 36,
                    height: 52,
                    child: Center(child: icon),
                  ),
                ),
              if (widget.horizontal)
                Positioned(
                  bottom: 0,
                  child: AnimatedOpacity(
                    opacity: _hovered ? 1 : 0,
                    duration: const Duration(milliseconds: 150),
                    child: _GlassDockLabel(widget.label),
                  ),
                )
              else
                Positioned(
                  left: 4,
                  right: 48,
                  child: AnimatedOpacity(
                    opacity: _hovered ? 1 : 0,
                    duration: const Duration(milliseconds: 120),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: _GlassDockLabel(widget.label),
                    ),
                  ),
                ),
              if (widget.showBadge)
                Positioned(
                  top: 7,
                  right: 7,
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: const BoxDecoration(
                      color: _sage,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GlassDockLabel extends StatelessWidget {
  const _GlassDockLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: Color(0xFF5C5C5C),
        fontSize: 10,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}

class CaptureDock extends StatelessWidget {
  const CaptureDock({
    super.key,
    required this.isRecording,
    required this.onRecord,
    required this.onCamera,
    required this.onUpload,
    required this.onInput,
    required this.onClipboard,
    required this.onClipWeb,
  });

  final bool isRecording;
  final VoidCallback onRecord;
  final VoidCallback onCamera;
  final VoidCallback onUpload;
  final VoidCallback onInput;
  final VoidCallback onClipboard;
  final VoidCallback onClipWeb;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(18, 4, 18, 14),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: _ink,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          MdAllDockButton(
            icon: isRecording ? Symbols.stop_circle : Symbols.mic,
            label: isRecording ? '停止' : '录音',
            onTap: onRecord,
            active: isRecording,
          ),
          MdAllDockButton(
            icon: Symbols.photo_camera,
            label: '拍照',
            onTap: onCamera,
          ),
          MdAllDockButton(
            icon: Symbols.upload_file,
            label: '上传',
            onTap: onUpload,
          ),
          MdAllDockButton(
            icon: Symbols.edit_square,
            label: '输入',
            onTap: onInput,
          ),
          MdAllDockButton(
            icon: Symbols.content_paste,
            label: '剪贴板',
            onTap: onClipboard,
          ),
          MdAllDockButton(
            icon: Symbols.travel_explore,
            label: '网页剪藏',
            onTap: onClipWeb,
          ),
        ],
      ),
    );
  }
}

class MdAllDockButton extends StatefulWidget {
  const MdAllDockButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  State<MdAllDockButton> createState() => _MdAllDockButtonState();
}

class _MdAllDockButtonState extends State<MdAllDockButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        container: true,
        button: true,
        label: widget.label,
        selected: widget.active,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Tooltip(
            message: widget.label,
            waitDuration: const Duration(milliseconds: 450),
            child: InkWell(
              onTap: widget.onTap,
              borderRadius: BorderRadius.circular(10),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                curve: Curves.easeOutCubic,
                transform: Matrix4.translationValues(0, _hovered ? -2 : 0, 0),
                decoration: BoxDecoration(
                  color: widget.active
                      ? const Color(0xFF8D2D2D)
                      : (_hovered
                            ? Colors.white.withValues(alpha: 0.12)
                            : Colors.transparent),
                  borderRadius: BorderRadius.circular(10),
                ),
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(widget.icon, color: _paper, size: 24),
                    const SizedBox(height: 5),
                    Text(
                      widget.label,
                      style: const TextStyle(
                        color: _paper,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14, top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 6),
          Text(subtitle, style: const TextStyle(color: Color(0xFF667067))),
        ],
      ),
    );
  }
}

class _CodeLine extends StatelessWidget {
  const _CodeLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: _ink2,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label: $value',
        style: const TextStyle(
          color: _paper,
          fontFamily: 'Menlo',
          fontSize: 12,
        ),
      ),
    );
  }
}

String buildMdAllMarkdown({
  required String title,
  required String sourceUrl,
  required String platform,
  String contentType = 'clipping',
  required String author,
  required String content,
  required String summary,
  required List<String> tags,
  required List<String> attachments,
  String category = '',
}) {
  final now = DateTime.now().toIso8601String();
  final tagYaml = tags.map(_yamlInlineString).join(', ');
  final attachmentYaml = attachments.isEmpty
      ? '[]'
      : '\n${attachments.map((item) => '  - ${_yamlInlineString(item)}').join('\n')}';
  final attachmentDetailsYaml = attachmentsDetailsYaml(attachments);
  final gallery = attachments
      .where(_isImageAttachment)
      .take(12)
      .map((item) => '![]($item)')
      .join('\n');
  return '''---
title: ${_yamlInlineString(title)}
source_url: ${_yamlInlineString(sourceUrl)}
source_platform: ${_yamlInlineString(platform)}
author: ${_yamlInlineString(author)}
created_at: ${_yamlInlineString(now)}
captured_at: ${_yamlInlineString(now)}
content_type: ${_yamlInlineString(normalizedContentType(contentType))}
category: ${_yamlInlineString(category.trim().isEmpty ? platformDisplayName(platform) : category.trim())}
summary: ${_yamlInlineString(summary)}
tags: [$tagYaml]
attachments: $attachmentYaml
attachment_details: $attachmentDetailsYaml
---

# $title

## AI 摘要

$summary

## 正文

$content

## Gallery

${gallery.isEmpty ? '暂无图片。' : gallery}

## 附件

${attachments.isEmpty ? '暂无附件。' : attachments.map(markdownAttachmentLink).join('\n')}

## 来源

${sourceUrl.isEmpty ? '- 手动输入或本地文件' : '- [$sourceUrl]($sourceUrl)'}
''';
}

Future<String?> loadMarkdownTemplateForPlatform(
  Directory root,
  String platform,
) async {
  for (final relative in markdownTemplateCandidates(platform)) {
    final file = File(p.join(root.path, relative));
    if (await file.exists()) {
      return file.readAsString();
    }
  }
  return null;
}

List<String> markdownTemplateCandidates(String platform) {
  final safePlatform = safeMarkdownFileStem(platform.trim()).toLowerCase();
  return [
    if (safePlatform.isNotEmpty && safePlatform != 'mdall-note')
      'Templates/$safePlatform.md',
    'Templates/default.md',
  ];
}

String renderMarkdownTemplate({
  required String template,
  required String title,
  required String sourceUrl,
  required String platform,
  String contentType = 'clipping',
  required String author,
  required String content,
  required String summary,
  required List<String> tags,
  required List<String> attachments,
  String category = '',
  DateTime? now,
}) {
  final timestamp = (now ?? DateTime.now()).toIso8601String();
  final gallery = attachments
      .where(_isImageAttachment)
      .take(12)
      .map((item) => '![]($item)')
      .join('\n');
  final attachmentsList = attachments.isEmpty
      ? '暂无附件。'
      : attachments.map(markdownAttachmentLink).join('\n');
  final attachmentDetails = attachmentsDetailsYaml(attachments);
  final replacements = <String, String>{
    'title': title,
    'source_url': sourceUrl,
    'platform': platform,
    'content_type': normalizedContentType(contentType),
    'author': author,
    'content': content,
    'summary': summary,
    'category': category.trim().isEmpty
        ? platformDisplayName(platform)
        : category.trim(),
    'tags': tags.join(', '),
    'tags_yaml': '[${tags.map(_yamlInlineString).join(', ')}]',
    'attachments': attachmentsList,
    'attachments_yaml': attachments.isEmpty
        ? '[]'
        : '\n${attachments.map((item) => '  - ${_yamlInlineString(item)}').join('\n')}',
    'attachment_details_yaml': attachmentDetails,
    'gallery': gallery.isEmpty ? '暂无图片。' : gallery,
    'created_at': timestamp,
    'captured_at': timestamp,
  };
  var rendered = template;
  for (final entry in replacements.entries) {
    rendered = rendered.replaceAll('{{${entry.key}}}', entry.value);
  }
  return rendered;
}

List<String> mdAllVaultFolders() => const [
  'Inbox',
  'Clippings/Xiaohongshu',
  'Clippings/WeChat',
  'Clippings/Zhihu',
  'Clippings/Douyin',
  'Clippings/Xiaoyuzhou',
  'Clippings/Bilibili',
  'Clippings/Weibo',
  'Clippings/Douban',
  'Clippings/Jike',
  'Clippings/Web',
  'Audio',
  'Video',
  'Images',
  'PDFs',
  'Documents',
  'Attachments',
  'Templates',
  'Workflows',
  'Workflows/Drafts',
  'Logs',
  'Backups',
];

String workflowDraftFileName(ApiWorkflowDraft draft, {DateTime? now}) {
  final timestamp = DateFormat('yyyyMMdd-HHmmss').format(now ?? DateTime.now());
  final name = safeMarkdownFileStem(draft.name);
  return '$timestamp-$name.json';
}

String workflowCreatorSessionFileName(WorkflowCreatorSession session) {
  final name = safeMarkdownFileStem(
    session.name.trim().isEmpty
        ? workflowCreatorDefaultName(session.type)
        : session.name,
  );
  return '${session.id}-$name.json';
}

List<File> sortedWorkflowJsonFiles(Directory workflowsDir) {
  if (!workflowsDir.existsSync()) return const [];
  final files = workflowsDir
      .listSync()
      .whereType<File>()
      .where((file) => p.extension(file.path).toLowerCase() == '.json')
      .toList();
  files.sort((a, b) {
    final aDraft = _tryReadWorkflowDraft(a);
    final bDraft = _tryReadWorkflowDraft(b);
    if (aDraft != null && bDraft != null) {
      final type = aDraft.primaryType.compareTo(bDraft.primaryType);
      if (type != 0) return type;
      final priority = aDraft.priority.compareTo(bDraft.priority);
      if (priority != 0) return priority;
    }
    final modified = b.lastModifiedSync().compareTo(a.lastModifiedSync());
    return modified == 0 ? a.path.compareTo(b.path) : modified;
  });
  return files;
}

List<File> sortedWorkflowCreatorSessionFiles(Directory draftsDir) {
  if (!draftsDir.existsSync()) return const [];
  final files = draftsDir
      .listSync()
      .whereType<File>()
      .where((file) => p.extension(file.path).toLowerCase() == '.json')
      .toList();
  files.sort((a, b) {
    final modified = b.lastModifiedSync().compareTo(a.lastModifiedSync());
    return modified == 0 ? a.path.compareTo(b.path) : modified;
  });
  return files;
}

ApiWorkflowDraft? _tryReadWorkflowDraft(File file) {
  try {
    final decoded = jsonDecode(file.readAsStringSync());
    if (decoded is! Map) return null;
    return ApiWorkflowDraft.fromJson(
      decoded.map((key, value) => MapEntry(key.toString(), value)),
    );
  } catch (_) {
    return null;
  }
}

const defaultTemplateReadme = '''
# mdAll Markdown 模板

你可以在这个文件夹里放 Markdown 模板，控制新笔记的生成格式。

优先级：

1. `Templates/{platform}.md`
2. `Templates/default.md`
3. mdAll 内置默认格式

常用平台名示例：

- `xiaohongshu`
- `wechat_article`
- `douyin`
- `audio_recording`
- `file`

可用占位符：

- `{{title}}`
- `{{summary}}`
- `{{content}}`
- `{{source_url}}`
- `{{platform}}`
- `{{content_type}}`
- `{{author}}`
- `{{category}}`
- `{{tags}}`
- `{{tags_yaml}}`
- `{{attachments}}`
- `{{attachments_yaml}}`
- `{{attachment_details_yaml}}`
- `{{gallery}}`
- `{{created_at}}`
- `{{captured_at}}`

示例：

```markdown
---
title: {{title}}
source_url: {{source_url}}
source_platform: {{platform}}
content_type: {{content_type}}
author: {{author}}
created_at: {{created_at}}
category: {{category}}
tags: {{tags_yaml}}
attachments: {{attachments_yaml}}
attachment_details: {{attachment_details_yaml}}
---

# {{title}}

## 摘要

{{summary}}

## 正文

{{content}}

## Gallery

{{gallery}}

## 附件

{{attachments}}
```
''';

Future<File> ensureTemplateReadme(Directory root) async {
  final file = File(p.join(root.path, 'Templates', 'README.md'));
  if (!await file.exists()) {
    await file.parent.create(recursive: true);
    await file.writeAsString(defaultTemplateReadme);
  }
  return file;
}

bool isUserMarkdownNoteFile(Directory root, File file) {
  if (!file.path.toLowerCase().endsWith('.md')) return false;
  final relative = p.relative(file.path, from: root.path);
  final segments = p.split(relative);
  if (segments.isEmpty || segments.first == '..') return false;
  final topLevel = segments.first.toLowerCase();
  return !const {
    'templates',
    'workflows',
    'logs',
    'backups',
    'archive',
    'trash',
  }.contains(topLevel);
}

const List<InboxNoteAction> inboxNoteMenuActions = [
  InboxNoteAction.multiSelect,
  InboxNoteAction.copyMarkdown,
  InboxNoteAction.share,
  InboxNoteAction.archive,
  InboxNoteAction.delete,
  InboxNoteAction.copySource,
  InboxNoteAction.copyPath,
];

String inboxNoteActionLabel(InboxNoteAction action) {
  switch (action) {
    case InboxNoteAction.multiSelect:
      return '多选';
    case InboxNoteAction.copyMarkdown:
      return '复制 Markdown';
    case InboxNoteAction.copyPath:
      return '复制文件路径';
    case InboxNoteAction.copySource:
      return '复制来源链接';
    case InboxNoteAction.share:
      return '分享';
    case InboxNoteAction.archive:
      return '归档';
    case InboxNoteAction.delete:
      return '删除';
  }
}

IconData inboxNoteActionIcon(InboxNoteAction action) {
  switch (action) {
    case InboxNoteAction.multiSelect:
      return Symbols.checklist;
    case InboxNoteAction.copyMarkdown:
      return Symbols.content_copy;
    case InboxNoteAction.copyPath:
      return Symbols.file_copy;
    case InboxNoteAction.copySource:
      return Symbols.link;
    case InboxNoteAction.share:
      return Symbols.ios_share;
    case InboxNoteAction.archive:
      return Symbols.archive;
    case InboxNoteAction.delete:
      return Symbols.delete;
  }
}

File archiveOrTrashNoteTarget({
  required Directory root,
  required File source,
  required String folder,
}) {
  final safeFolder = safeMarkdownFileStem(folder).isEmpty
      ? 'Archive'
      : safeMarkdownFileStem(folder);
  return uniqueFileCandidate(
    File(p.join(root.path, safeFolder, p.basename(source.path))),
  );
}

InboxSelectionIntent inboxSelectionIntentFromPressedKeys(
  Set<LogicalKeyboardKey> keys,
) {
  if (keys.contains(LogicalKeyboardKey.shiftLeft) ||
      keys.contains(LogicalKeyboardKey.shiftRight)) {
    return InboxSelectionIntent.extend;
  }
  if (keys.contains(LogicalKeyboardKey.metaLeft) ||
      keys.contains(LogicalKeyboardKey.metaRight) ||
      keys.contains(LogicalKeyboardKey.controlLeft) ||
      keys.contains(LogicalKeyboardKey.controlRight)) {
    return InboxSelectionIntent.toggle;
  }
  return InboxSelectionIntent.replace;
}

Set<String> updateInboxSelection({
  required List<CaptureItem> items,
  required Set<String> currentPaths,
  required CaptureItem clicked,
  required String? anchorPath,
  required InboxSelectionIntent intent,
}) {
  switch (intent) {
    case InboxSelectionIntent.replace:
      return {clicked.path};
    case InboxSelectionIntent.toggle:
      final next = {...currentPaths};
      if (!next.remove(clicked.path)) {
        next.add(clicked.path);
      }
      return next.isEmpty ? {clicked.path} : next;
    case InboxSelectionIntent.extend:
      final anchor = anchorPath ?? clicked.path;
      final paths = items.map((item) => item.path).toList();
      final anchorIndex = paths.indexOf(anchor);
      final clickedIndex = paths.indexOf(clicked.path);
      if (anchorIndex < 0 || clickedIndex < 0) return {clicked.path};
      final start = math.min(anchorIndex, clickedIndex);
      final end = math.max(anchorIndex, clickedIndex);
      return {...currentPaths, ...paths.sublist(start, end + 1)};
  }
}

List<CaptureItem> selectedItemsFromPaths(
  List<CaptureItem> items,
  Set<String> selectedPaths,
) {
  return items.where((item) => selectedPaths.contains(item.path)).toList();
}

String permissionStatusLabel(PermissionStatus status) {
  if (status.isGranted) return '已允许';
  if (status.isLimited) return '部分允许';
  if (status.isPermanentlyDenied) return '需到系统设置开启';
  if (status.isDenied) return '未允许';
  if (status.isRestricted) return '受系统限制';
  return '未知';
}

String taskLabelForTextInput(String input) {
  final url = firstUrlInText(input);
  if (url != null) return '${platformDisplayName(platformFromUrl(url))}剪藏';
  final compact = input.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (compact.isEmpty) return '文本整理';
  return compact.characters.length > 18
      ? '${compact.characters.take(18)}...'
      : compact;
}

const Duration duplicateCaptureWindow = Duration(minutes: 3);

String captureDedupKey(String input) {
  final normalized = normalizeSharedText([input]);
  final url = firstUrlInText(normalized);
  return (url ?? normalized).trim();
}

bool captureRecentlyCompleted({
  required String key,
  required String? lastKey,
  required DateTime? lastAt,
  required DateTime now,
  Duration window = duplicateCaptureWindow,
}) {
  if (key.isEmpty || lastKey == null || lastAt == null || key != lastKey) {
    return false;
  }
  final elapsed = now.difference(lastAt);
  return !elapsed.isNegative && elapsed <= window;
}

String? webClipUrlCandidate({
  required String typedText,
  required String clipboardText,
}) {
  final typedUrl = firstUrlInText(normalizeSharedText([typedText]));
  if (typedUrl != null) return typedUrl;
  return firstUrlInText(normalizeSharedText([clipboardText]));
}

String taskLabelForFiles(List<String> paths) {
  if (paths.isEmpty) return '文件导入';
  if (paths.length == 1) return '导入 ${p.basename(paths.first)}';
  return '导入 ${paths.length} 个文件';
}

String readableTaskError(Object error) {
  final text = error.toString().replaceFirst('Exception: ', '').trim();
  if (text.isEmpty) return '未知错误';
  return text.characters.length > 140
      ? '${text.characters.take(140)}...'
      : text;
}

String preferredAiTitle(String aiTitle, String fallbackTitle) {
  final clean = aiTitle.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.isEmpty) return fallbackTitle;
  if (const {'无标题', '未命名', '内容整理', 'Markdown 笔记'}.contains(clean)) {
    return fallbackTitle;
  }
  return clean.characters.length > 40
      ? clean.characters.take(40).toString()
      : clean;
}

String taskStatusLabel(ProcessingTaskStatus status) {
  return switch (status) {
    ProcessingTaskStatus.queued => '排队中',
    ProcessingTaskStatus.running => '处理中',
    ProcessingTaskStatus.succeeded => '已完成',
    ProcessingTaskStatus.failed => '失败',
  };
}

IconData taskStatusIcon(ProcessingTaskStatus status) {
  return switch (status) {
    ProcessingTaskStatus.queued => Symbols.schedule,
    ProcessingTaskStatus.running => Symbols.sync,
    ProcessingTaskStatus.succeeded => Symbols.check_circle,
    ProcessingTaskStatus.failed => Symbols.error,
  };
}

Color taskStatusColor(ProcessingTaskStatus status) {
  return switch (status) {
    ProcessingTaskStatus.queued => const Color(0xFF667067),
    ProcessingTaskStatus.running => _sage,
    ProcessingTaskStatus.succeeded => _sage,
    ProcessingTaskStatus.failed => _rust,
  };
}

String taskStatusNotice(ProcessingTask task) {
  final status = taskStatusLabel(task.status);
  if (task.status == ProcessingTaskStatus.failed && task.error != null) {
    return '${task.label}$status：${task.error}';
  }
  return '${task.label}$status';
}

String processingTaskKindLabel(String kind) {
  return switch (kind) {
    'text' => '文本/链接',
    'files' => '文件导入',
    'recording' => '录音',
    'media_text' => '媒体转文字',
    _ => kind.trim().isEmpty ? '任务' : kind,
  };
}

String processingTaskDurationLabel(ProcessingTask task, {DateTime? now}) {
  final end = task.completedAt ?? now ?? DateTime.now();
  final elapsed = end.difference(task.createdAt);
  if (elapsed.isNegative) return '刚刚开始';
  if (elapsed.inSeconds < 1) return '少于 1 秒';
  if (elapsed.inMinutes < 1) return '${elapsed.inSeconds} 秒';
  if (elapsed.inHours < 1) {
    final seconds = elapsed.inSeconds.remainder(60);
    return seconds == 0
        ? '${elapsed.inMinutes} 分钟'
        : '${elapsed.inMinutes} 分 $seconds 秒';
  }
  final minutes = elapsed.inMinutes.remainder(60);
  return minutes == 0
      ? '${elapsed.inHours} 小时'
      : '${elapsed.inHours} 小时 $minutes 分钟';
}

String compactTaskPayload(String payload) {
  final clean = payload.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean.isEmpty) return '';
  return clean.characters.length > 96
      ? '${clean.characters.take(96)}...'
      : clean;
}

String processingTaskFilesLabel(List<String> paths) {
  if (paths.isEmpty) return '';
  final names = paths.take(3).map(p.basename).join('、');
  if (paths.length <= 3) return names;
  return '$names 等 ${paths.length} 个文件';
}

List<TaskDetailLine> processingTaskDetailLines(
  ProcessingTask task,
  List<WorkflowRunDiagnostic> diagnostics, {
  DateTime? now,
}) {
  final lines = <TaskDetailLine>[
    TaskDetailLine('类型', processingTaskKindLabel(task.kind)),
    TaskDetailLine('状态', taskStatusLabel(task.status)),
    TaskDetailLine(
      task.completedAt == null ? '已耗时' : '耗时',
      processingTaskDurationLabel(task, now: now),
    ),
  ];
  final payload = compactTaskPayload(task.payload);
  if (payload.isNotEmpty) {
    lines.add(TaskDetailLine('输入', payload));
  }
  final files = processingTaskFilesLabel(task.filePaths);
  if (files.isNotEmpty) {
    lines.add(TaskDetailLine('附件', files));
  }
  if (task.error != null && task.error!.trim().isNotEmpty) {
    lines.add(TaskDetailLine('错误', task.error!.trim(), warning: true));
  }
  final relatedDiagnostics = diagnostics
      .where((item) => task.status == ProcessingTaskStatus.failed || !item.ok)
      .take(2)
      .toList();
  if (relatedDiagnostics.isNotEmpty) {
    lines.add(
      TaskDetailLine(
        '诊断',
        relatedDiagnostics.map(workflowDiagnosticSummary).join('\n'),
        warning: relatedDiagnostics.any((item) => !item.ok),
      ),
    );
  }
  return lines;
}

String workflowDiagnosticSummary(WorkflowRunDiagnostic item) {
  final status = item.statusCode == null ? '' : ' HTTP ${item.statusCode}';
  final message = item.message.replaceAll(RegExp(r'\s+'), ' ').trim();
  final cleanMessage = message.characters.length > 96
      ? '${message.characters.take(96)}...'
      : message;
  return '${item.workflowName} · ${item.stage}$status：$cleanMessage';
}

String workflowDiagnosticIdentity(WorkflowRunDiagnostic item) {
  return [
    item.workflowName,
    item.stage,
    item.statusCode?.toString() ?? '',
    item.createdAt.toIso8601String(),
    item.message,
  ].map((part) => part.replaceAll('|', r'\|')).join('|');
}

String mediaAutoProcessTaskLabel({
  required int imageCount,
  required int audioCount,
  required int videoCount,
}) {
  final parts = [
    if (imageCount > 0) '$imageCount 张图片 OCR',
    if (audioCount > 0) '$audioCount 段音频转写',
    if (videoCount > 0) '$videoCount 个视频转写',
  ];
  return parts.isEmpty ? '媒体转文字' : parts.join('、');
}

CapturedMediaTextPolicy capturedMediaTextPolicyFromStorage(String? value) {
  return switch (value?.trim()) {
    'ask' => CapturedMediaTextPolicy.ask,
    'linksOnly' ||
    'links_only' ||
    'none' ||
    'off' => CapturedMediaTextPolicy.linksOnly,
    _ => CapturedMediaTextPolicy.auto,
  };
}

String capturedMediaTextPolicyLabel(CapturedMediaTextPolicy policy) {
  return switch (policy) {
    CapturedMediaTextPolicy.auto => '自动处理',
    CapturedMediaTextPolicy.ask => '每次询问',
    CapturedMediaTextPolicy.linksOnly => '仅保存附件',
  };
}

String capturedMediaTextPolicyDescription(CapturedMediaTextPolicy policy) {
  return switch (policy) {
    CapturedMediaTextPolicy.auto => '按下方图片、音频、视频开关自动进入对应工作流。',
    CapturedMediaTextPolicy.ask => '每次保存剪藏后弹窗确认本次要不要 OCR 或转写。',
    CapturedMediaTextPolicy.linksOnly => '只保存附件链接和 S3 地址，不自动抽取正文。',
  };
}

String capturePreflightTitleForText(String input) {
  final urls = urlsInText(input);
  if (urls.length > 1) return '检测到 ${urls.length} 个链接';
  if (urls.length == 1) return '检测到网页链接';
  return '检测到一段文字';
}

String capturePreflightActionForText(String input) {
  final urls = urlsInText(input);
  if (urls.length > 1) return '是否逐条进行全文采集？';
  if (urls.length == 1) return '是否进行全文采集？';
  return '是否整理为 Markdown 笔记？';
}

String capturePreflightFileSummary(List<String> paths) {
  final kinds = paths.map(workflowInputKindForFilePath).toList();
  final images = kinds.where((kind) => kind == 'image').length;
  final audio = kinds.where((kind) => kind == 'audio').length;
  final videos = kinds.where((kind) => kind == 'video').length;
  final documents = kinds
      .where(
        (kind) => kind == 'pdf' || kind == 'document' || kind == 'spreadsheet',
      )
      .length;
  final other = paths.length - images - audio - videos - documents;
  final parts = [
    if (images > 0) '$images 张图片',
    if (audio > 0) '$audio 段音频',
    if (videos > 0) '$videos 个视频',
    if (documents > 0) '$documents 个文档/表格',
    if (other > 0) '$other 个附件',
  ];
  return parts.isEmpty ? '${paths.length} 个文件' : parts.join('、');
}

bool capturePreflightFilesCanExtractText(List<String> paths) {
  return paths
      .map(workflowInputKindForFilePath)
      .any(
        (kind) =>
            kind == 'image' ||
            kind == 'audio' ||
            kind == 'video' ||
            kind == 'pdf' ||
            kind == 'document' ||
            kind == 'spreadsheet',
      );
}

String safeMarkdownFileStem(String title) {
  final normalized = title
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '-')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final fallback = normalized.isEmpty ? 'mdAll-note' : normalized;
  return fallback.characters.take(80).toString();
}

String normalizedNotePathPattern(String pattern) {
  final trimmed = pattern.trim();
  if (trimmed.isEmpty) return defaultNotePathPattern;
  final normalized = trimmed
      .replaceAll('\\', '/')
      .replaceAll(RegExp(r'/+'), '/');
  if (normalized.startsWith('/') || normalized.split('/').contains('..')) {
    return defaultNotePathPattern;
  }
  return normalized.endsWith('.md') ? normalized : '$normalized.md';
}

String normalizedContentType(String value) {
  final normalized = value
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_-]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '');
  return normalized.isEmpty ? 'clipping' : normalized;
}

String importedFilesContentType(Set<String> inputKinds) {
  final normalized = inputKinds.map(normalizedWorkflowInputKind).toSet();
  if (normalized.isEmpty) return 'file_import';
  if (normalized.length > 1) return 'mixed_import';
  return switch (normalized.first) {
    'image' => 'image',
    'audio' => 'audio',
    'video' => 'video',
    'pdf' => 'pdf',
    'document' => 'document',
    'spreadsheet' => 'spreadsheet',
    _ => 'file',
  };
}

String renderVaultNoteRelativePath({
  required String pattern,
  required String fallbackFolder,
  required String title,
  required String markdown,
  required DateTime now,
}) {
  final safePattern = normalizedNotePathPattern(pattern);
  final platform = _frontmatterValue(markdown, 'source_platform') ?? 'manual';
  final contentType = _frontmatterValue(markdown, 'content_type') ?? 'clipping';
  final firstTag =
      firstFrontmatterTag(markdown) ?? platformDisplayName(platform);
  final replacements = {
    'folder': fallbackFolder,
    'date': DateFormat('yyyyMMdd-HHmmss').format(now),
    'year': DateFormat('yyyy').format(now),
    'month': DateFormat('MM').format(now),
    'day': DateFormat('dd').format(now),
    'platform': platform,
    'type': contentType,
    'first_tag': firstTag,
    'title': title,
  };
  var rendered = safePattern;
  for (final entry in replacements.entries) {
    rendered = rendered.replaceAll(
      '{${entry.key}}',
      entry.key == 'folder'
          ? safeRelativePath(entry.value)
          : safePathSegment(entry.value),
    );
  }
  final segments = rendered
      .replaceAll('\\', '/')
      .split('/')
      .where((segment) => segment.trim().isNotEmpty)
      .map(safePathSegment)
      .toList();
  if (segments.isEmpty) {
    return renderVaultNoteRelativePath(
      pattern: defaultNotePathPattern,
      fallbackFolder: fallbackFolder,
      title: title,
      markdown: markdown,
      now: now,
    );
  }
  final last = segments.removeLast();
  final fileName = last.toLowerCase().endsWith('.md') ? last : '$last.md';
  return p.joinAll([...segments, fileName]);
}

String safePathSegment(String value) {
  final cleaned = safeMarkdownFileStem(
    value,
  ).replaceAll(RegExp(r'^\.+$'), 'mdAll-note').trim();
  return cleaned.isEmpty ? 'mdAll-note' : cleaned;
}

String safeRelativePath(String value) {
  final segments = value
      .replaceAll('\\', '/')
      .split('/')
      .where((segment) => segment.trim().isNotEmpty && segment.trim() != '..')
      .map(safePathSegment)
      .toList();
  return segments.isEmpty ? 'Inbox' : segments.join('/');
}

String? firstFrontmatterTag(String markdown) {
  final match = RegExp(
    r'^tags:\s*\[(.*?)\]',
    multiLine: true,
  ).firstMatch(markdown);
  final raw = match?.group(1);
  if (raw == null) return null;
  final tag = raw
      .split(',')
      .map((tag) => tag.replaceAll('"', '').replaceAll("'", '').trim())
      .firstWhere((tag) => tag.isNotEmpty, orElse: () => '');
  return tag.isEmpty ? null : tag;
}

String safeAttachmentFileName(String filePath) {
  final basename = p.basename(filePath).trim();
  if (_extensionOnlyAttachmentNames.contains(basename.toLowerCase())) {
    return 'mdAll-note$basename';
  }
  final extension = p.extension(basename);
  final stem = p.basenameWithoutExtension(basename);
  final safeStem = safeMarkdownFileStem(stem.isEmpty ? basename : stem);
  final safeExtension = extension.replaceAll(
    RegExp(r'[\\/:*?"<>|\x00-\x1F\s]'),
    '',
  );
  return '$safeStem$safeExtension';
}

const _extensionOnlyAttachmentNames = {
  '.png',
  '.jpg',
  '.jpeg',
  '.webp',
  '.gif',
  '.heic',
  '.mp3',
  '.m4a',
  '.wav',
  '.aac',
  '.mp4',
  '.mov',
  '.pdf',
  '.docx',
  '.doc',
  '.xlsx',
  '.xls',
  '.csv',
  '.txt',
  '.md',
};

const double sideMenuInlineBreakpoint = 980;
const double drawerSwipeStartMaxX = 28;
const double drawerSwipeOpenDistance = 130;
const double drawerSwipeMaxVerticalDrift = 110;

enum MdAllResponsiveLayout { mobileSinglePane, noteEditorTwoPane, threeColumn }

MdAllResponsiveLayout mdAllResponsiveLayoutForWidth(double width) {
  if (width < sideMenuInlineBreakpoint) {
    return MdAllResponsiveLayout.mobileSinglePane;
  }
  if (width < responsiveThreeColumnBreakpoint) {
    return MdAllResponsiveLayout.noteEditorTwoPane;
  }
  return MdAllResponsiveLayout.threeColumn;
}

bool shouldUseDesktopWorkspace(double width) =>
    mdAllResponsiveLayoutForWidth(width) !=
    MdAllResponsiveLayout.mobileSinglePane;

bool shouldUseInlineSideMenu(double width) =>
    mdAllResponsiveLayoutForWidth(width) == MdAllResponsiveLayout.threeColumn;

bool shouldUseThreeColumnLayout(double width) =>
    mdAllResponsiveLayoutForWidth(width) == MdAllResponsiveLayout.threeColumn;

bool drawerSwipeShouldOpen({
  required double screenWidth,
  required Offset start,
  required Offset current,
  required bool drawerOpen,
}) {
  if (drawerOpen || screenWidth >= sideMenuInlineBreakpoint) return false;
  if (start.dx > drawerSwipeStartMaxX) return false;
  final delta = current - start;
  return delta.dx > drawerSwipeOpenDistance &&
      delta.dy.abs() < drawerSwipeMaxVerticalDrift;
}

bool editorUsesSplitPreview(double maxWidth) => false;

bool shouldOpenEditorOnInboxSelect(double maxWidth) =>
    !shouldUseThreeColumnLayout(maxWidth);

String importedAttachmentVaultFolder(String filePath) {
  final extension = p.extension(filePath).toLowerCase();
  if (const {
    '.png',
    '.jpg',
    '.jpeg',
    '.webp',
    '.gif',
    '.bmp',
    '.heic',
    '.heif',
    '.avif',
  }.contains(extension)) {
    return 'Images';
  }
  if (const {
    '.mp3',
    '.m4a',
    '.aac',
    '.wav',
    '.flac',
    '.ogg',
    '.opus',
  }.contains(extension)) {
    return 'Audio';
  }
  if (const {
    '.mp4',
    '.mov',
    '.m4v',
    '.webm',
    '.mkv',
    '.avi',
  }.contains(extension)) {
    return 'Video';
  }
  if (extension == '.pdf') {
    return 'PDFs';
  }
  if (const {
    '.doc',
    '.docx',
    '.xls',
    '.xlsx',
    '.csv',
    '.tsv',
    '.md',
    '.markdown',
    '.txt',
    '.log',
    '.json',
    '.html',
    '.htm',
  }.contains(extension)) {
    return 'Documents';
  }
  return 'Attachments';
}

String workflowInputKindForFilePath(String filePath) {
  final extension = p.extension(filePath).toLowerCase();
  if (importedAttachmentVaultFolder(filePath) == 'Images') return 'image';
  if (importedAttachmentVaultFolder(filePath) == 'Audio') return 'audio';
  if (importedAttachmentVaultFolder(filePath) == 'Video') return 'video';
  if (extension == '.pdf') return 'pdf';
  if (const {'.doc', '.docx', '.rtf'}.contains(extension)) return 'document';
  if (const {'.xls', '.xlsx', '.csv', '.tsv'}.contains(extension)) {
    return 'spreadsheet';
  }
  return 'file';
}

bool shouldAutoExtractImportedKind({
  required String inputKind,
  required bool master,
  required bool images,
  required bool audio,
  required bool video,
  required bool documents,
}) {
  if (!master) return false;
  return switch (normalizedWorkflowInputKind(inputKind)) {
    'image' => images,
    'audio' => audio,
    'video' => video,
    'pdf' || 'document' || 'spreadsheet' || 'file' => documents,
    _ => documents,
  };
}

String workflowInputKindLabel(String inputKind) {
  return switch (normalizedWorkflowInputKind(inputKind)) {
    'link' => '链接',
    'image' => '图片',
    'audio' => '音频',
    'video' => '视频',
    'pdf' => 'PDF',
    'document' => '文档',
    'spreadsheet' => '表格',
    _ => '文件',
  };
}

Map<String, String> workflowFileVariables({
  required File file,
  required String attachmentUrl,
  required String inputKind,
}) {
  final kind = normalizedWorkflowInputKind(inputKind);
  return {
    'attachment_url': attachmentUrl,
    'file_url': attachmentUrl,
    'media_url': attachmentUrl,
    if (kind == 'video') 'video_url': attachmentUrl,
    if (kind == 'audio') 'audio_url': attachmentUrl,
    if (kind == 'image') 'image_url': attachmentUrl,
    if (kind == 'audio' || kind == 'video')
      'transcription_source_url': attachmentUrl,
    'file_path': file.path,
    'file_name': p.basename(file.path),
    'file_stem': p.basenameWithoutExtension(file.path),
    'file_extension': p.extension(file.path).replaceFirst('.', ''),
    'input_kind': kind,
  };
}

Map<String, String> workflowAttachmentVariables({
  required String attachmentUrl,
  required String inputKind,
}) {
  final kind = normalizedWorkflowInputKind(inputKind);
  final uri = Uri.tryParse(attachmentUrl);
  final path = uri?.path.trim().isNotEmpty == true ? uri!.path : attachmentUrl;
  final fileName = p.basename(path);
  return {
    'attachment_url': attachmentUrl,
    'file_url': attachmentUrl,
    'media_url': attachmentUrl,
    if (kind == 'video') 'video_url': attachmentUrl,
    if (kind == 'audio') 'audio_url': attachmentUrl,
    if (kind == 'image') 'image_url': attachmentUrl,
    if (kind == 'audio' || kind == 'video')
      'transcription_source_url': attachmentUrl,
    'file_path': attachmentUrl,
    'file_name': fileName.isEmpty ? 'attachment' : fileName,
    'file_stem': p.basenameWithoutExtension(fileName),
    'file_extension': p.extension(fileName).replaceFirst('.', ''),
    'input_kind': kind,
  };
}

String vaultRelativeAttachmentLink({
  required String? rootPath,
  required String filePath,
}) {
  if (rootPath == null || rootPath.trim().isEmpty) {
    return filePath;
  }
  final normalizedRoot = p.normalize(rootPath);
  final normalizedFile = p.normalize(filePath);
  if (normalizedFile == normalizedRoot ||
      p.isWithin(normalizedRoot, normalizedFile)) {
    return markdownLinkPath(
      p.relative(normalizedFile, from: normalizedRoot).replaceAll('\\', '/'),
    );
  }
  return filePath;
}

String markdownLinkPath(String path) {
  return path
      .split('/')
      .map((segment) => Uri.encodeComponent(segment))
      .join('/');
}

String attachmentDisplayLabel(String value) {
  final uri = Uri.tryParse(value);
  String candidate = '';
  if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
    candidate = uri.pathSegments.isEmpty ? uri.host : uri.pathSegments.last;
  } else {
    final pathOnly = value.split(RegExp(r'[?#]')).first.replaceAll('\\', '/');
    candidate = p.basename(pathOnly);
  }
  if (candidate.trim().isEmpty) return value;
  try {
    candidate = Uri.decodeComponent(candidate);
  } catch (_) {
    // Keep the original candidate when a third-party URL contains invalid escapes.
  }
  return candidate.length > 80 ? '${candidate.substring(0, 77)}...' : candidate;
}

String markdownAttachmentLink(String value) {
  return '- [${escapeMarkdownLinkText(attachmentDisplayLabel(value))}]($value)';
}

String escapeMarkdownLinkText(String value) {
  return value
      .replaceAll('\\', '\\\\')
      .replaceAll('[', r'\[')
      .replaceAll(']', r'\]');
}

bool isRemoteAttachmentLink(String value) {
  final uri = Uri.tryParse(value);
  return uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
}

String? firstUrlInText(String input) {
  final urls = urlsInText(input);
  return urls.isEmpty ? null : urls.first;
}

List<String> urlsInText(String input) {
  final urls = <String>[];
  final seen = <String>{};
  final matches = RegExp(r'https?://[^\s<>"\u3000]+').allMatches(input);
  for (final match in matches) {
    final url = match
        .group(0)!
        .replaceFirst(RegExp(r'[，。！？、；：）\]\}]+$'), '')
        .trim();
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) continue;
    if (seen.add(url)) {
      urls.add(url);
    }
  }
  return urls;
}

String normalizeSourceUrlForDuplicateCheck(String input) {
  final url = firstUrlInText(input.trim()) ?? input.trim();
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) return url;
  return uri.removeFragment().toString();
}

String normalizeSharedText(List<String> items) {
  final lines = <String>[];
  final seen = <String>{};
  for (final item in items) {
    for (final line in item.split(RegExp(r'\r?\n'))) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      if (seen.add(trimmed)) {
        lines.add(trimmed);
      }
    }
  }
  return lines.join('\n').trim();
}

List<String> clipboardPayloadTextItems(Map<String, dynamic> payload) {
  final texts = payload['texts'];
  if (texts is List) {
    return texts
        .map((item) => item?.toString().trim() ?? '')
        .where((item) => item.isNotEmpty)
        .toList();
  }
  final text = payload['text']?.toString().trim();
  return text == null || text.isEmpty ? const [] : [text];
}

List<String> clipboardPayloadFilePaths(Map<String, dynamic> payload) {
  final files = payload['files'];
  if (files is! List) return const [];
  return files
      .map((item) => item?.toString().trim() ?? '')
      .where((item) => item.isNotEmpty)
      .toList();
}

bool clipboardPayloadHasContent(Map<String, dynamic> payload) {
  return clipboardPayloadTextItems(payload).isNotEmpty ||
      clipboardPayloadFilePaths(payload).isNotEmpty;
}

String clipboardCaptureResultNotice({
  required String text,
  required int fileCount,
}) {
  if (text.trim().isNotEmpty && fileCount > 0) {
    return '剪贴板文字和 $fileCount 个附件已进入整理队列';
  }
  if (fileCount > 0) return '剪贴板 $fileCount 个附件已进入导入队列';
  if (text.trim().isNotEmpty) return '剪贴板文字已进入整理队列';
  return '剪贴板里没有可整理内容';
}

List<String> sharedMediaTextItems(List<SharedMediaFile> items) {
  return items
      .where(
        (item) =>
            item.type == SharedMediaType.text ||
            item.type == SharedMediaType.url,
      )
      .map((item) => item.path.trim())
      .where((item) => item.isNotEmpty)
      .toList();
}

List<String> sharedTextContentItems(List<String> items) {
  return items.where((item) => sharedFilePathFromText(item) == null).toList();
}

List<String> sharedTextFilePaths(List<String> items) {
  return items.map(sharedFilePathFromText).whereType<String>().toList();
}

String? sharedFilePathFromText(String value) {
  final text = value.trim();
  if (text.isEmpty) return null;
  if (text.startsWith('content://')) return text;
  if (text.startsWith('file://')) {
    final uri = Uri.tryParse(text);
    if (uri == null || uri.scheme != 'file') return null;
    final path = uri.toFilePath();
    return path.trim().isEmpty ? null : path;
  }
  if (text.startsWith('/') && !text.startsWith('//')) return text;
  return null;
}

bool isAndroidSharePath(String value) {
  final text = value.trim();
  if (text.isEmpty) return false;
  return text.startsWith('content://') ||
      text.startsWith('file://') ||
      (text.startsWith('/') && !text.startsWith('//'));
}

String androidShareImportUri(String value) {
  final text = value.trim();
  if (text.startsWith('/') && !text.startsWith('//')) {
    return Uri.file(text).toString();
  }
  return text;
}

List<String> sharedMediaFilePaths(List<SharedMediaFile> items) {
  return items
      .where(
        (item) =>
            item.type != SharedMediaType.text &&
            item.type != SharedMediaType.url,
      )
      .map((item) => item.path.trim())
      .where((item) => item.isNotEmpty)
      .toList();
}

String androidShareSourceUrl(String batchId) {
  final clean = batchId.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '-');
  return 'mdall://android-share/${clean.isEmpty ? 'shared' : clean}';
}

bool _workflowMethodHasBody(String method) {
  return const {'POST', 'PUT', 'PATCH', 'DELETE'}.contains(method);
}

String normalizedWorkflowMethod(String value) {
  final method = value.trim().toUpperCase();
  return const {'GET', 'POST', 'PUT', 'PATCH', 'DELETE'}.contains(method)
      ? method
      : 'GET';
}

const List<String> workflowVariableTokens = [
  '{url}',
  '{url_encoded}',
  '{url_apihz}',
  '{attachment_url}',
  '{attachment_url_encoded}',
  '{file_name}',
  '{file_path}',
  '{input_kind}',
  '{image_url}',
  '{audio_url}',
  '{video_url}',
  '{media_url}',
];

String requestDesignerSummary(ApiWorkflowDraft draft) {
  final parts = [
    normalizedWorkflowMethod(draft.method),
    if (draft.headers.isNotEmpty) 'Headers ${draft.headers.length}',
    if (draft.queryParams.isNotEmpty) 'Query ${draft.queryParams.length}',
    if (draft.bodyTemplate.trim().isNotEmpty) 'Body',
    workflowInputKindsText(draft.inputKinds),
    '字段 ${draft.fields.length}',
  ];
  return parts.join(' · ');
}

void insertWorkflowToken(TextEditingController controller, String token) {
  final value = controller.value;
  final text = value.text;
  final selection = value.selection;
  if (!selection.isValid) {
    controller.text = text.isEmpty ? token : '$text$token';
    controller.selection = TextSelection.collapsed(
      offset: controller.text.length,
    );
    return;
  }
  final start = math.max(0, math.min(selection.start, text.length));
  final end = math.max(start, math.min(selection.end, text.length));
  final next = text.replaceRange(start, end, token);
  controller.value = TextEditingValue(
    text: next,
    selection: TextSelection.collapsed(offset: start + token.length),
  );
}

bool _headersContain(Map<String, String> headers, String name) {
  final lower = name.toLowerCase();
  return headers.keys.any((key) => key.toLowerCase() == lower);
}

String renderWorkflowTemplate(
  String template,
  String inputUrl, [
  Map<String, String> variables = const {},
]) {
  var rendered = template
      .replaceAll('{url}', inputUrl)
      .replaceAll('{url_encoded}', Uri.encodeComponent(inputUrl))
      .replaceAll('{url_apihz}', apiHzUrlValue(inputUrl));
  for (final entry in variables.entries) {
    rendered = rendered
        .replaceAll('{${entry.key}}', entry.value)
        .replaceAll('{${entry.key}_encoded}', Uri.encodeComponent(entry.value));
  }
  return rendered;
}

Map<String, String> workflowInputVariables({
  required String input,
  required String inputKind,
}) {
  final kind = normalizedWorkflowInputKind(inputKind);
  final uri = Uri.tryParse(input);
  final path = uri?.path.trim().isNotEmpty == true ? uri!.path : input;
  final fileName = p.basename(path);
  return {
    'attachment_url': input,
    'file_url': input,
    'media_url': input,
    if (kind == 'image') 'image_url': input,
    if (kind == 'audio') 'audio_url': input,
    if (kind == 'video') 'video_url': input,
    if (kind == 'audio' || kind == 'video') 'transcription_source_url': input,
    'file_path': input,
    'file_name': fileName.isEmpty ? 'input' : fileName,
    'file_stem': p.basenameWithoutExtension(fileName),
    'file_extension': p.extension(fileName).replaceFirst('.', ''),
    'input_kind': kind,
  };
}

String renderWorkflowEndpoint(
  String template,
  String inputUrl, [
  Map<String, String> variables = const {},
]) {
  var rendered = template
      .replaceAll('{url_encoded}', Uri.encodeComponent(inputUrl))
      .replaceAll('{url_apihz}', Uri.encodeComponent(apiHzUrlValue(inputUrl)))
      .replaceAll('{url}', Uri.encodeComponent(inputUrl));
  for (final entry in variables.entries) {
    rendered = rendered
        .replaceAll('{${entry.key}_encoded}', Uri.encodeComponent(entry.value))
        .replaceAll('{${entry.key}}', Uri.encodeComponent(entry.value));
  }
  return rendered;
}

String apiHzUrlValue(String inputUrl) => inputUrl.replaceAll('&', '<>');

String workflowRequestBody(
  ApiWorkflowDraft draft,
  String inputUrl, [
  Map<String, String> variables = const {},
]) {
  final template = draft.bodyTemplate.trim();
  if (template.isEmpty) {
    return jsonEncode({
      'url': inputUrl,
      if (variables.isNotEmpty) ...variables,
    });
  }
  return renderWorkflowTemplate(template, inputUrl, variables);
}

Map<String, String> parseWorkflowHeaders(String text) {
  final headers = <String, String>{};
  for (final line in text.split(RegExp(r'\r?\n'))) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final separator = trimmed.indexOf(':');
    if (separator <= 0) continue;
    final name = trimmed.substring(0, separator).trim();
    final value = trimmed.substring(separator + 1).trim();
    if (name.isNotEmpty && value.isNotEmpty) {
      headers[name] = value;
    }
  }
  return headers;
}

String workflowHeadersText(Map<String, String> headers) {
  return headers.entries
      .map((entry) => '${entry.key}: ${entry.value}')
      .join('\n');
}

String upsertWorkflowHeaderText({
  required String text,
  required String name,
  required String value,
}) {
  final cleanName = name.trim();
  final cleanValue = value.trim();
  if (cleanName.isEmpty || cleanValue.isEmpty) return text.trim();
  final headers = parseWorkflowHeaders(text);
  final existingKey = headers.keys.firstWhere(
    (key) => key.toLowerCase() == cleanName.toLowerCase(),
    orElse: () => cleanName,
  );
  headers[existingKey] = cleanValue;
  return workflowHeadersText(headers);
}

Map<String, String> parseWorkflowQueryParams(String text) {
  final query = <String, String>{};
  for (final line in text.split(RegExp(r'\r?\n'))) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final separator = trimmed.indexOf('=');
    if (separator <= 0) continue;
    final name = trimmed.substring(0, separator).trim();
    final value = trimmed.substring(separator + 1).trim();
    if (name.isNotEmpty) {
      query[name] = value;
    }
  }
  return query;
}

String workflowQueryText(Map<String, String> queryParams) {
  return queryParams.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('\n');
}

Map<String, String> renderWorkflowQueryParams(
  Map<String, String> queryParams,
  String inputUrl, [
  Map<String, String> variables = const {},
]) {
  return queryParams.map(
    (key, value) =>
        MapEntry(key, renderWorkflowTemplate(value, inputUrl, variables)),
  );
}

Set<String> parseWorkflowInputKinds(Object? value) {
  final raw = switch (value) {
    List items => items.map((item) => item.toString()).join(','),
    Set items => items.map((item) => item.toString()).join(','),
    Iterable items => items.map((item) => item.toString()).join(','),
    String text => text,
    _ => 'link',
  };
  final kinds = raw
      .split(RegExp(r'[,，\s/]+'))
      .map(normalizedWorkflowInputKind)
      .where((kind) => kind.isNotEmpty)
      .toSet();
  return kinds.isEmpty ? {'link'} : kinds;
}

String workflowInputKindsText(Set<String> inputKinds) {
  final values = inputKinds.toList()..sort();
  return values.join(', ');
}

const List<String> workflowCreatorTypes = [
  'link_capture',
  'image_to_text',
  'media_to_text',
  'pdf_to_markdown',
  'word_to_markdown',
  'excel_to_markdown',
];

String workflowCreatorTypeLabel(String type) {
  return switch (type) {
    'image_to_text' => '图片转文字',
    'media_to_text' => '音频/视频转文字',
    'pdf_to_markdown' => 'PDF 转 Markdown',
    'word_to_markdown' => 'Word 转 Markdown',
    'excel_to_markdown' => 'Excel 转 Markdown',
    _ => '链接内容抓取',
  };
}

IconData workflowCreatorTypeIcon(String type) {
  return switch (type) {
    'image_to_text' => Symbols.image_search,
    'media_to_text' => Symbols.graphic_eq,
    'pdf_to_markdown' => Symbols.picture_as_pdf,
    'word_to_markdown' => Symbols.description,
    'excel_to_markdown' => Symbols.table_chart,
    _ => Symbols.link,
  };
}

String workflowCreatorTypeFromInputKinds(Set<String> inputKinds) {
  final kinds = inputKinds.map(normalizedWorkflowInputKind).toSet();
  if (kinds.contains('pdf')) return 'pdf_to_markdown';
  if (kinds.contains('document')) return 'word_to_markdown';
  if (kinds.contains('spreadsheet')) return 'excel_to_markdown';
  if (kinds.contains('image')) return 'image_to_text';
  if (kinds.contains('audio') || kinds.contains('video')) {
    return 'media_to_text';
  }
  return 'link_capture';
}

String workflowCreatorDefaultName(String type) {
  return '${workflowCreatorTypeLabel(type)}工作流';
}

String workflowCreatorInitialMessage(String type) {
  final label = workflowCreatorTypeLabel(type);
  final inputHint = switch (type) {
    'image_to_text' => '图片 OCR API 的文档、curl、示例 JSON，或告诉我图片 URL/文件字段该怎么传。',
    'media_to_text' => '音频/视频转写 API 的文档、curl、示例 JSON，或告诉我媒体文件字段和返回转写文本字段。',
    'pdf_to_markdown' =>
      'PDF 转 Markdown API 的文档、curl、示例 JSON，或告诉我 PDF 文件字段和返回 Markdown 字段。',
    'word_to_markdown' =>
      'Word 转 Markdown API 的文档、curl、示例 JSON，或告诉我文档文件字段和返回正文/Markdown 字段。',
    'excel_to_markdown' =>
      'Excel 转 Markdown API 的文档、curl、示例 JSON，或告诉我表格文件字段和返回 Markdown/表格字段。',
    _ => '链接抓取 API 的文档、curl、Swagger、示例 JSON，或直接用自然语言说明请求和返回。',
  };
  return '我们来创建「$label」工作流。请粘贴 $inputHint 我会先生成可确认的请求配置、参数含义、返回字段语义和 Markdown 正文模板；测试通过前不会启用。';
}

Set<String> workflowCreatorInputKinds(String type) {
  return switch (type) {
    'image_to_text' => {'image'},
    'media_to_text' => {'audio', 'video'},
    'pdf_to_markdown' => {'pdf'},
    'word_to_markdown' => {'document'},
    'excel_to_markdown' => {'spreadsheet'},
    _ => {'link'},
  };
}

String workflowCreatorPrompt({
  required String type,
  required String instructions,
}) {
  final label = workflowCreatorTypeLabel(type);
  return '''
工作流类型：$type（$label）

请把下面的 API 使用说明转换成 mdAll 可执行的 API 工作流配置。

配置目标：
- 识别 Endpoint、Method、Header、Query、Body、鉴权字段、超时、重试和成功判断。
- 请求参数需要按含义理解：认证凭据、被处理对象、固定参数、每次调用前选择的参数、系统生成参数。
- 返回参数需要映射到标题、用户名、头像、原文链接、正文内容、正文媒体、转写文本、表格、摘要、标签等 mdAll 字段。
- 如果说明里缺少凭证值，只保留占位符，凭证由用户在测试页填写。

API 使用说明：
${instructions.trim()}
''';
}

String workflowCreatorRevisionPrompt({
  required String type,
  required String request,
  required ApiWorkflowDraft currentDraft,
}) {
  final encoder = const JsonEncoder.withIndent('  ');
  final label = workflowCreatorTypeLabel(type);
  return '''
工作流类型：$type（$label）

用户正在通过对话修改一个已经生成的 mdAll API 工作流草稿。

请基于“当前工作流草稿”和“用户修改要求”输出完整的新工作流 JSON：
- 保留用户没有要求修改的配置。
- 用户用自然语言指出字段含义时，要同步更新 response_roles、fields 和 Markdown 正文模板。
- 用户说某个请求参数是认证凭据、被处理对象、固定参数、每次调用选择或系统生成时，要同步更新 parameter_roles。
- 用户要求调整正文顺序时，要同步更新 body_template_fields 或 body_template_blocks。
- 如果用户要求链接匹配规则，例如 *toutiao.com*，请写入 notes 中的 url_match_rules。
- 未真实测试通过时必须保持 enabled=false 且 test_passed=false。

当前工作流草稿：
${encoder.convert(currentDraft.toJson())}

用户修改要求：
${request.trim()}
''';
}

ApiWorkflowDraft applyLocalWorkflowRevision(
  ApiWorkflowDraft draft,
  String request,
) {
  final userRequest = _workflowRevisionUserRequest(request);
  final lower = userRequest.toLowerCase();
  var next = draft;
  final methodMatch = RegExp(
    r'\b(GET|POST|PUT|PATCH|DELETE)\b',
    caseSensitive: false,
  ).firstMatch(userRequest);
  if (methodMatch != null) {
    next = next.copyWith(
      method: methodMatch.group(1)!.toUpperCase(),
      enabled: false,
      testPassed: false,
    );
  }

  final responseRoles = {...next.responseRoles};
  for (final entry in next.fields.entries) {
    final key = entry.key;
    final value = entry.value;
    if (_revisionMentionsField(userRequest, key, value)) {
      if (userRequest.contains('正文') || lower.contains('content')) {
        responseRoles[key] = 'content';
      } else if (userRequest.contains('标题') || lower.contains('title')) {
        responseRoles[key] = 'title';
      } else if (userRequest.contains('作者') || lower.contains('author')) {
        responseRoles[key] = 'author';
      } else if (userRequest.contains('图片') || lower.contains('image')) {
        responseRoles[key] = 'images';
      } else if (userRequest.contains('视频') || lower.contains('video')) {
        responseRoles[key] = 'videos';
      } else if (userRequest.contains('音频') || lower.contains('audio')) {
        responseRoles[key] = 'audios';
      } else if (userRequest.contains('转写') || userRequest.contains('字幕')) {
        responseRoles[key] = 'transcript';
      }
    }
  }
  if (!mapEquals(responseRoles, next.responseRoles)) {
    next = next.copyWith(
      responseRoles: responseRoles,
      enabled: false,
      testPassed: false,
    );
  }

  final bodyFields = [...parseWorkflowBodyTemplateFields(next.notes)];
  if (bodyFields.isNotEmpty &&
      (userRequest.contains('图片放到正文最后') ||
          userRequest.contains('图片放最后') ||
          lower.contains('images last'))) {
    bodyFields
      ..remove('images')
      ..add('images');
    next = next.copyWith(
      notes: upsertWorkflowBodyTemplateNotes(
        notes: next.notes,
        fields: bodyFields,
        renderModes: parseWorkflowBodyTemplateRenderModes(next.notes),
      ),
      enabled: false,
      testPassed: false,
    );
  }

  final urlRules = _urlMatchRulesFromRevision(userRequest);
  if (urlRules.isNotEmpty) {
    final existingRules = parseWorkflowUrlMatchRules(next.notes);
    next = next.copyWith(
      notes: upsertWorkflowUrlMatchRulesNotes(
        notes: next.notes,
        rules: [
          ...existingRules,
          for (final rule in urlRules)
            if (!existingRules.contains(rule)) rule,
        ],
      ),
      enabled: false,
      testPassed: false,
    );
  }
  return next;
}

String _workflowRevisionUserRequest(String request) {
  const marker = '用户修改要求：';
  final index = request.lastIndexOf(marker);
  if (index < 0) return request;
  return request.substring(index + marker.length).trim();
}

bool _revisionMentionsField(String request, String key, String value) {
  return request.contains(key) ||
      request.contains(value) ||
      request.contains(key.split('.').last) ||
      request.contains(value.split('.').last.replaceAll('[]', ''));
}

List<String> _urlMatchRulesFromRevision(String request) {
  final rules = <String>[];
  final wildcardMatches = RegExp(
    r'\*[\w.-]+\.[a-zA-Z]{2,}\*',
  ).allMatches(request);
  for (final match in wildcardMatches) {
    final value = match.group(0);
    if (value != null) rules.add(value);
  }
  final domainMatches = RegExp(
    r'(?<![@\w.-])(?:[\w-]+\.)+(?:com|cn|net|org|io|app|dev|co|edu|gov)(?![\w.-])',
    caseSensitive: false,
  ).allMatches(request);
  for (final match in domainMatches) {
    final domain = match.group(0);
    if (domain == null) continue;
    final rule = '*$domain*';
    if (!rules.contains(rule)) rules.add(rule);
  }
  return rules;
}

const Map<String, String> workflowParameterRoleLabels = {
  'credential': '认证凭据',
  'input_object': '被处理对象',
  'fixed_value': '固定参数',
  'runtime_choice': '每次调用选择',
  'system_generated': '系统生成',
};

const Map<String, String> workflowResponseRoleLabels = {
  'title': '标题',
  'author': '作者',
  'author_avatar': '作者头像',
  'source_url': '原文链接',
  'content': '正文内容',
  'markdown': 'Markdown 正文',
  'images': '正文图片',
  'videos': '正文视频',
  'audios': '正文音频',
  'attachments': '附件',
  'transcript': '转写文本',
  'tables': '表格',
  'summary': '摘要',
  'tags': '标签',
  'published_at': '发布时间',
  'platform': '平台',
};

Map<String, String> workflowRequestParameters(ApiWorkflowDraft draft) {
  final params = <String, String>{};
  for (final entry in draft.headers.entries) {
    params['headers.${entry.key}'] = entry.value;
  }
  for (final entry in draft.queryParams.entries) {
    params['query.${entry.key}'] = entry.value;
  }
  for (final entry in parseWorkflowBodyParameters(draft.bodyTemplate).entries) {
    params['body.${entry.key}'] = entry.value;
  }
  for (final placeholder in workflowTemplatePlaceholders(draft.bodyTemplate)) {
    final key = 'body.$placeholder';
    params.putIfAbsent(key, () => '{$placeholder}');
  }
  if (params.isEmpty && draft.endpoint.contains('{')) {
    params['endpoint'] = draft.endpoint;
  }
  return params;
}

Set<String> workflowTemplatePlaceholders(String template) {
  return RegExp(r'\{([a-zA-Z_][a-zA-Z0-9_]*)\}')
      .allMatches(template)
      .map((match) => match.group(1) ?? '')
      .where((value) => value.isNotEmpty)
      .toSet();
}

Map<String, List<String>> workflowRuntimeChoiceParameters(
  ApiWorkflowDraft draft,
) {
  final result = <String, List<String>>{};
  for (final entry in draft.parameterRoles.entries) {
    if (entry.value != 'runtime_choice') continue;
    result[entry.key] = draft.parameterOptions[entry.key] ?? const [];
  }
  return result;
}

String workflowParameterDisplayName(String key) {
  if (key.startsWith('headers.')) return '请求头 ${key.substring(8)}';
  if (key.startsWith('query.')) return 'URL 参数 ${key.substring(6)}';
  if (key.startsWith('body.')) return '请求体 ${key.substring(5)}';
  return key;
}

String workflowParameterScopeLabel(String scope) {
  return switch (scope) {
    'headers' => '请求头',
    'query' => 'URL 参数',
    'body' => '请求体',
    _ => '请求',
  };
}

Future<Map<String, String>?> showWorkflowRuntimeChoiceDialog(
  BuildContext context,
  ApiWorkflowDraft draft, {
  String? title,
  String description = '这个工作流包含每次调用都要选择的参数。取消后不会发送 API 请求。',
  String confirmLabel = '继续调用',
}) async {
  final choices = workflowRuntimeChoiceParameters(draft);
  if (choices.isEmpty) return const {};
  final selected = <String, String>{
    for (final entry in choices.entries)
      entry.key: entry.value.isNotEmpty ? entry.value.first : '',
  };
  final textControllers = <String, TextEditingController>{};
  final result = await showDialog<Map<String, String>>(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            title: Text(title ?? '${draft.name} 参数选择'),
            content: SizedBox(
              width: 460,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(description),
                  const SizedBox(height: 12),
                  for (final entry in choices.entries) ...[
                    if (entry.value.isNotEmpty)
                      DropdownButtonFormField<String>(
                        initialValue: selected[entry.key],
                        decoration: InputDecoration(
                          labelText: workflowParameterDisplayName(entry.key),
                        ),
                        items: [
                          for (final option in entry.value)
                            DropdownMenuItem(
                              value: option,
                              child: Text(option),
                            ),
                        ],
                        onChanged: (value) {
                          if (value == null) return;
                          setDialogState(() => selected[entry.key] = value);
                        },
                      )
                    else
                      TextField(
                        controller: textControllers.putIfAbsent(
                          entry.key,
                          () => TextEditingController(),
                        ),
                        decoration: InputDecoration(
                          labelText: workflowParameterDisplayName(entry.key),
                          hintText: '本次调用要发送的值',
                        ),
                        onChanged: (value) => selected[entry.key] = value,
                      ),
                    const SizedBox(height: 10),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () {
                  final clean = selected.map(
                    (key, value) => MapEntry(key, value.trim()),
                  );
                  if (clean.values.any((value) => value.isEmpty)) return;
                  Navigator.of(dialogContext).pop(clean);
                },
                child: Text(confirmLabel),
              ),
            ],
          );
        },
      );
    },
  );
  for (final controller in textControllers.values) {
    controller.dispose();
  }
  return result;
}

ApiWorkflowDraft applyWorkflowRuntimeChoices(
  ApiWorkflowDraft draft,
  Map<String, String> choices,
) {
  var headers = Map<String, String>.from(draft.headers);
  var queryParams = Map<String, String>.from(draft.queryParams);
  var bodyTemplate = draft.bodyTemplate;
  for (final entry in choices.entries) {
    final value = entry.value.trim();
    if (value.isEmpty) continue;
    if (entry.key.startsWith('headers.')) {
      headers[entry.key.substring(8)] = value;
    } else if (entry.key.startsWith('query.')) {
      queryParams[entry.key.substring(6)] = value;
    } else if (entry.key.startsWith('body.')) {
      bodyTemplate = updateWorkflowBodyParameterText(
        bodyTemplate: bodyTemplate,
        name: entry.key.substring(5),
        value: value,
      );
    }
  }
  return draft.copyWith(
    headers: headers,
    queryParams: queryParams,
    bodyTemplate: bodyTemplate,
  );
}

Map<String, String> parseWorkflowBodyParameters(String bodyTemplate) {
  final text = bodyTemplate.trim();
  if (text.isEmpty) return const {};
  try {
    final decoded = jsonDecode(text);
    if (decoded is Map) {
      return decoded.map(
        (key, value) => MapEntry(key.toString(), value?.toString() ?? ''),
      );
    }
  } catch (_) {
    // Fall through to form-style parsing.
  }
  final params = <String, String>{};
  for (final part in text.split('&')) {
    final index = part.indexOf('=');
    if (index <= 0) continue;
    params[part.substring(0, index).trim()] = part.substring(index + 1).trim();
  }
  return params;
}

String updateWorkflowBodyParameterText({
  required String bodyTemplate,
  required String name,
  required String value,
}) {
  final cleanName = name.trim();
  if (cleanName.isEmpty) return bodyTemplate.trim();
  final text = bodyTemplate.trim();
  if (text.isEmpty) {
    return jsonEncode({cleanName: value});
  }
  try {
    final decoded = jsonDecode(text);
    if (decoded is Map) {
      final next = decoded.map((key, value) => MapEntry(key.toString(), value));
      next[cleanName] = value;
      return jsonEncode(next);
    }
  } catch (_) {
    // Fall through to form-style text.
  }
  final params = parseWorkflowBodyParameters(text);
  params[cleanName] = value;
  if (text.contains('&') && !text.contains('\n')) {
    return params.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('&');
  }
  return workflowQueryText(params);
}

String removeWorkflowBodyParameterText({
  required String bodyTemplate,
  required String name,
}) {
  final cleanName = name.trim();
  if (cleanName.isEmpty) return bodyTemplate.trim();
  final text = bodyTemplate.trim();
  if (text.isEmpty) return text;
  try {
    final decoded = jsonDecode(text);
    if (decoded is Map) {
      final next = decoded.map((key, value) => MapEntry(key.toString(), value));
      next.remove(cleanName);
      return next.isEmpty ? '' : jsonEncode(next);
    }
  } catch (_) {
    // Fall through to form-style text.
  }
  final params = parseWorkflowBodyParameters(text)..remove(cleanName);
  if (params.isEmpty) return '';
  if (text.contains('&') && !text.contains('\n')) {
    return params.entries
        .map((entry) => '${entry.key}=${entry.value}')
        .join('&');
  }
  return workflowQueryText(params);
}

Map<String, String> inferWorkflowParameterRoles(ApiWorkflowDraft draft) {
  return workflowRequestParameters(
    draft,
  ).map((key, value) => MapEntry(key, inferWorkflowParameterRole(key, value)));
}

String inferWorkflowParameterRole(String key, String value) {
  final text = '$key $value'.toLowerCase();
  if (RegExp(
    r'(authorization|token|secret|api[-_ ]?key|access[-_ ]?key|bearer|basic|password|credential)',
  ).hasMatch(text)) {
    return 'credential';
  }
  if (RegExp(
    r'\{(url|url_encoded|url_apihz|attachment_url|file_url|media_url|image_url|audio_url|video_url|transcription_source_url|file_path)\}',
  ).hasMatch(text)) {
    return 'input_object';
  }
  if (RegExp(
    r'\{(file_name|input_kind|captured_at|timestamp)\}',
  ).hasMatch(text)) {
    return 'system_generated';
  }
  if (RegExp(r'(choice|enum|option|select|可选|选择)').hasMatch(text)) {
    return 'runtime_choice';
  }
  return 'fixed_value';
}

Map<String, String> inferWorkflowResponseRoles(Map<String, String> fields) {
  return fields.map((key, _) => MapEntry(key, inferWorkflowResponseRole(key)));
}

String inferWorkflowResponseRole(String field) {
  final normalized = field.toLowerCase();
  if (const {'avatar', 'author_avatar', 'headimgurl'}.contains(normalized)) {
    return 'author_avatar';
  }
  if (const {'video', 'videos'}.contains(normalized)) return 'videos';
  if (const {'audio', 'audios'}.contains(normalized)) return 'audios';
  if (workflowResponseRoleLabels.containsKey(normalized)) return normalized;
  return 'content';
}

const List<String> workflowBodyTemplateDefaultFields = [
  'title',
  'summary',
  'content',
  'markdown',
  'transcript',
  'images',
  'videos',
  'audios',
  'attachments',
  'tables',
  'tags',
];

const String workflowBodyTemplateNotesMarker = 'mdall_body_template_fields:';
const String workflowUrlMatchRulesNotesMarker = 'mdall_url_match_rules:';
const String workflowBodyTemplateSourceMarker = 'mdall_body_template_source:';
const String workflowBodyTemplateRenderModesMarker =
    'mdall_body_template_render_modes:';

List<String> parseWorkflowBodyTemplateFields(String notes) {
  for (final line in notes.split(RegExp(r'\r?\n'))) {
    final trimmed = line.trim();
    if (!trimmed.startsWith(workflowBodyTemplateNotesMarker)) continue;
    final raw = trimmed.substring(workflowBodyTemplateNotesMarker.length);
    return raw
        .split(',')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toSet()
        .toList();
  }
  return const [];
}

String upsertWorkflowBodyTemplateNotes({
  required String notes,
  required List<String> fields,
  String? source,
  Map<String, String> renderModes = const {},
}) {
  final cleanFields = fields
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toSet()
      .toList();
  final cleanRenderModes = {
    for (final entry in renderModes.entries)
      if (cleanFields.contains(entry.key) &&
          normalizeWorkflowRenderMode(entry.value) !=
              defaultWorkflowRenderMode(entry.key))
        entry.key: normalizeWorkflowRenderMode(entry.value),
  };
  final cleanNotes = notes
      .split(RegExp(r'\r?\n'))
      .where((line) => !line.trim().startsWith(workflowBodyTemplateNotesMarker))
      .where(
        (line) => !line.trim().startsWith(workflowBodyTemplateSourceMarker),
      )
      .where(
        (line) =>
            !line.trim().startsWith(workflowBodyTemplateRenderModesMarker),
      )
      .join('\n')
      .trim();
  if (cleanFields.isEmpty) return cleanNotes;
  final templateLine =
      '$workflowBodyTemplateNotesMarker ${cleanFields.join(', ')}';
  final sourceLine = source == null || source.trim().isEmpty
      ? ''
      : '\n$workflowBodyTemplateSourceMarker ${source.trim()}';
  final renderLine = cleanRenderModes.isEmpty
      ? ''
      : '\n$workflowBodyTemplateRenderModesMarker ${cleanRenderModes.entries.map((entry) => '${entry.key}=${entry.value}').join(', ')}';
  return cleanNotes.isEmpty
      ? '$templateLine$sourceLine$renderLine'
      : '$cleanNotes\n$templateLine$sourceLine$renderLine';
}

String workflowBodyTemplateSource(String notes) {
  for (final line in notes.split(RegExp(r'\r?\n'))) {
    final trimmed = line.trim();
    if (trimmed.startsWith(workflowBodyTemplateSourceMarker)) {
      return trimmed.substring(workflowBodyTemplateSourceMarker.length).trim();
    }
  }
  return 'local';
}

Map<String, String> parseWorkflowBodyTemplateRenderModes(String notes) {
  for (final line in notes.split(RegExp(r'\r?\n'))) {
    final trimmed = line.trim();
    if (!trimmed.startsWith(workflowBodyTemplateRenderModesMarker)) continue;
    final raw = trimmed.substring(workflowBodyTemplateRenderModesMarker.length);
    final result = <String, String>{};
    for (final item in raw.split(',')) {
      final parts = item.split('=');
      if (parts.length != 2) continue;
      final field = parts.first.trim();
      final mode = normalizeWorkflowRenderMode(parts.last);
      if (field.isNotEmpty) result[field] = mode;
    }
    return result;
  }
  return const {};
}

List<String> parseWorkflowUrlMatchRules(String notes) {
  for (final line in notes.split(RegExp(r'\r?\n'))) {
    final trimmed = line.trim();
    if (!trimmed.startsWith(workflowUrlMatchRulesNotesMarker)) continue;
    return parseWorkflowUrlMatchRulesText(
      trimmed.substring(workflowUrlMatchRulesNotesMarker.length),
    );
  }
  return const [];
}

List<String> parseWorkflowUrlMatchRulesText(String text) {
  return text
      .split(RegExp(r'[,，\n]'))
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toSet()
      .toList();
}

String workflowUrlMatchRulesText(ApiWorkflowDraft draft) {
  return parseWorkflowUrlMatchRules(draft.notes).join('\n');
}

String upsertWorkflowUrlMatchRulesNotes({
  required String notes,
  required List<String> rules,
}) {
  final cleanRules = rules
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toSet()
      .toList();
  final cleanNotes = notes
      .split(RegExp(r'\r?\n'))
      .where(
        (line) => !line.trim().startsWith(workflowUrlMatchRulesNotesMarker),
      )
      .join('\n')
      .trim();
  if (cleanRules.isEmpty) return cleanNotes;
  final line = '$workflowUrlMatchRulesNotesMarker ${cleanRules.join(', ')}';
  return cleanNotes.isEmpty ? line : '$cleanNotes\n$line';
}

bool workflowMatchesUrl(ApiWorkflowDraft draft, String input) {
  if (!draft.inputKinds.contains('link')) return true;
  final rules = parseWorkflowUrlMatchRules(draft.notes);
  if (rules.isEmpty) return true;
  final text = input.toLowerCase();
  return rules.any((rule) {
    final pattern = rule.trim().toLowerCase();
    if (pattern.isEmpty) return false;
    final escaped = RegExp.escape(pattern).replaceAll(r'\*', '.*');
    return RegExp(escaped).hasMatch(text);
  });
}

int workflowUrlMatchSpecificity(ApiWorkflowDraft draft, String input) {
  if (!draft.inputKinds.contains('link')) return 0;
  final rules = parseWorkflowUrlMatchRules(draft.notes);
  if (rules.isEmpty) return 0;
  return workflowMatchesUrl(draft, input) ? 1 : -1;
}

bool workflowMayHandleInput(
  ApiWorkflowDraft draft,
  String input, {
  String inputKind = 'link',
}) {
  if (!draft.enabled) return false;
  if (!workflowAppliesToInputKind(draft, inputKind)) return false;
  if (normalizedWorkflowInputKind(inputKind) != 'link') return true;
  return workflowUrlMatchSpecificity(draft, input) >= 0;
}

bool workflowDraftCanEnable({
  required ApiWorkflowDraft draft,
  required ApiTestResult? testResult,
  required bool dirtySinceTest,
}) {
  if (dirtySinceTest) return false;
  return draft.testPassed || (testResult?.ok ?? false);
}

List<ApiWorkflowDraft> sortedWorkflowDraftsForInput(
  Iterable<ApiWorkflowDraft> drafts,
  String input, {
  String inputKind = 'link',
}) {
  final normalizedKind = normalizedWorkflowInputKind(inputKind);
  final candidates = drafts
      .where(
        (draft) => workflowMayHandleInput(draft, input, inputKind: inputKind),
      )
      .toList();
  candidates.sort((a, b) {
    final aSpecificity = normalizedKind == 'link'
        ? workflowUrlMatchSpecificity(a, input)
        : 0;
    final bSpecificity = normalizedKind == 'link'
        ? workflowUrlMatchSpecificity(b, input)
        : 0;
    final bySpecificity = bSpecificity.compareTo(aSpecificity);
    if (bySpecificity != 0) return bySpecificity;
    final byPriority = a.priority.compareTo(b.priority);
    if (byPriority != 0) return byPriority;
    return a.name.compareTo(b.name);
  });
  return candidates;
}

String normalizedWorkflowInputKind(String value) {
  final text = value.trim().toLowerCase();
  return switch (text) {
    '链接' || 'url' || 'web' || 'clip' || 'clipping' => 'link',
    '图片' || 'image' || 'img' || 'image_url' || 'ocr' => 'image',
    '音频' ||
    'audio' ||
    'audio_url' ||
    'speech' ||
    'stt' ||
    'transcription' => 'audio',
    '视频' || 'video' || 'video_url' => 'video',
    'pdf' => 'pdf',
    'word' || 'doc' || 'docx' || '文档' || 'document' => 'document',
    'excel' || 'xlsx' || 'csv' || '表格' || 'spreadsheet' => 'spreadsheet',
    'file' || 'file_url' || 'attachment' || 'asset' || '附件' || '文件' =>
      'file',
    _ => text,
  };
}

bool workflowAppliesToInputKind(ApiWorkflowDraft draft, String inputKind) {
  final normalized = normalizedWorkflowInputKind(inputKind);
  return draft.inputKinds.contains(normalized) ||
      draft.inputKinds.contains('file');
}

String workflowCreatorTypeForInputKind(String inputKind) {
  return switch (normalizedWorkflowInputKind(inputKind)) {
    'image' => 'image_to_text',
    'audio' || 'video' => 'media_to_text',
    'pdf' => 'pdf_to_markdown',
    'document' => 'word_to_markdown',
    'spreadsheet' => 'excel_to_markdown',
    'link' => 'link_capture',
    _ => 'link_capture',
  };
}

String remoteAttachmentFileName(Uri uri, String? contentType) {
  final basename = p.basename(uri.path).trim();
  final hasUsableName =
      basename.isNotEmpty && basename != '/' && basename.contains('.');
  final extension = hasUsableName
      ? p.extension(basename)
      : _extensionFromContentType(contentType);
  final stem = hasUsableName
      ? safeMarkdownFileStem(p.basenameWithoutExtension(basename))
      : 'remote-attachment';
  final timestamp = DateFormat('yyyyMMdd-HHmmss').format(DateTime.now());
  return '$timestamp-$stem$extension';
}

class DataUriAttachment {
  const DataUriAttachment({required this.contentType, required this.bytes});

  final String contentType;
  final List<int> bytes;
}

DataUriAttachment? decodeDataUriAttachment(String value) {
  final match = RegExp(
    r'^data:([^;,]+)?((?:;[^,]*)*),(.*)$',
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(value.trim());
  if (match == null) return null;
  final contentType = match.group(1)?.trim().toLowerCase();
  final metadata = match.group(2)?.toLowerCase() ?? '';
  final payload = match.group(3) ?? '';
  if (payload.isEmpty) return null;
  try {
    final bytes = metadata.contains(';base64')
        ? base64Decode(payload)
        : utf8.encode(Uri.decodeComponent(payload));
    if (bytes.isEmpty) return null;
    return DataUriAttachment(
      contentType: contentType == null || contentType.isEmpty
          ? 'application/octet-stream'
          : contentType,
      bytes: bytes,
    );
  } catch (_) {
    return null;
  }
}

String dataUriAttachmentFileName(String contentType, {DateTime? now}) {
  final timestamp = DateFormat('yyyyMMdd-HHmmss').format(now ?? DateTime.now());
  final extension = _extensionFromContentType(contentType);
  return '$timestamp-inline-attachment${extension.isEmpty ? '.bin' : extension}';
}

String _extensionFromContentType(String? contentType) {
  final type = contentType?.split(';').first.trim().toLowerCase() ?? '';
  return switch (type) {
    'image/jpeg' => '.jpg',
    'image/png' => '.png',
    'image/webp' => '.webp',
    'image/gif' => '.gif',
    'video/mp4' => '.mp4',
    'audio/mpeg' => '.mp3',
    'audio/mp4' => '.m4a',
    'application/pdf' => '.pdf',
    _ => '',
  };
}

String noteLocationActionLabel({required bool isMacOS}) {
  return isMacOS ? '在 Finder 定位' : '复制笔记路径';
}

String importedFilesMarkdownContent({
  required List<String> extractedSections,
  required bool autoExtractText,
}) {
  if (!autoExtractText) {
    return '这些文件已进入 mdAll Vault。已按设置跳过正文抽取，只保留附件链接。';
  }
  final extractedContent = extractedSections.join('\n\n---\n\n').trim();
  return extractedContent.isEmpty
      ? '这些文件已进入 mdAll Vault。非文字附件已按设置上传到对象存储；当前格式暂未抽取出可读正文。'
      : extractedContent;
}

String importedFilesNoteTitle(List<String> paths) {
  final basenames = paths.map((path) => p.basename(path)).toList();
  if (basenames.isEmpty) return '文件导入';
  if (basenames.length == 1) {
    final stem = p.basenameWithoutExtension(basenames.first).trim();
    return stem.isEmpty ? basenames.first : stem;
  }
  final counts = <String, int>{};
  for (final path in paths) {
    final label = workflowInputKindLabel(workflowInputKindForFilePath(path));
    counts[label] = (counts[label] ?? 0) + 1;
  }
  final parts = counts.entries
      .map((entry) => '${entry.key} ${entry.value}')
      .join('、');
  return '${basenames.length} 个文件：$parts';
}

String importedFilesSummaryFallback({
  required int attachmentCount,
  required int extractedCount,
  required bool autoExtractText,
}) {
  if (!autoExtractText) {
    return '已导入 $attachmentCount 个附件，并按设置跳过正文抽取。';
  }
  if (extractedCount <= 0) {
    return '已导入 $attachmentCount 个附件，正文抽取待工作流处理。';
  }
  return '已导入 $attachmentCount 个附件，其中 $extractedCount 个已抽取为 Markdown 正文。';
}

String importedFilesResultNotice({
  required int attachmentCount,
  required int extractedCount,
  required int skippedCount,
  required bool autoExtractText,
}) {
  if (attachmentCount <= 0) {
    return skippedCount > 0 ? '没有可导入的文件，已跳过 $skippedCount 个不可读取项目' : '没有可导入的文件';
  }
  final skipped = skippedCount > 0 ? '，跳过 $skippedCount 个不可读取项目' : '';
  if (!autoExtractText) {
    return '已导入 $attachmentCount 个文件，仅保留附件链接$skipped';
  }
  return '已导入 $attachmentCount 个文件，抽取正文 $extractedCount 个$skipped';
}

Future<File> writeMarkdownShareFile({
  required Directory directory,
  required String title,
  required String markdown,
}) async {
  await directory.create(recursive: true);
  final fileTitle = markdownTitleForShare(markdown, title);
  final file = File(
    p.join(directory.path, '${safeMarkdownFileStem(fileTitle)}.md'),
  );
  final target = uniqueFileCandidate(file);
  await target.writeAsString(markdown, flush: true);
  return target;
}

File uniqueFileCandidate(File desired) {
  if (!desired.existsSync()) return desired;
  final dir = p.dirname(desired.path);
  final extension = p.extension(desired.path);
  final stem = p.basenameWithoutExtension(desired.path);
  for (var index = 2; index < 10000; index += 1) {
    final candidate = File(p.join(dir, '$stem-$index$extension'));
    if (!candidate.existsSync()) return candidate;
  }
  return File(
    p.join(dir, '$stem-${DateTime.now().microsecondsSinceEpoch}$extension'),
  );
}

String markdownTitleForShare(String markdown, String fallback) {
  final h1 = RegExp(
    r'^#\s+(.+)$',
    multiLine: true,
  ).firstMatch(markdown)?.group(1);
  final title = h1 ?? _frontmatterValue(markdown, 'title') ?? fallback;
  final trimmed = title.trim();
  return trimmed.isEmpty ? 'mdAll-note' : trimmed;
}

String _yamlInlineString(String value) => jsonEncode(value);

String attachmentsDetailsYaml(List<String> attachments) {
  if (attachments.isEmpty) return '[]';
  return '\n${attachments.map((item) {
    final label = attachmentDisplayLabel(item);
    return ['  - name: ${_yamlInlineString(label)}', '    type: ${_yamlInlineString(attachmentKind(item))}', '    url: ${_yamlInlineString(item)}', '    storage: ${_yamlInlineString(isRemoteAttachmentLink(item) ? 'remote' : 'local')}'].join('\n');
  }).join('\n')}';
}

String attachmentKind(String item) {
  final path = (Uri.tryParse(item)?.path ?? item).toLowerCase();
  if (_isImageAttachment(item)) return 'image';
  if (RegExp(r'\.(mp4|mov|m4v|webm|mkv|avi|m3u8)$').hasMatch(path)) {
    return 'video';
  }
  if (RegExp(r'\.(mp3|m4a|aac|wav|flac|ogg|opus)$').hasMatch(path)) {
    return 'audio';
  }
  if (path.endsWith('.pdf')) return 'pdf';
  if (RegExp(r'\.(doc|docx|rtf)$').hasMatch(path)) return 'document';
  if (RegExp(r'\.(xls|xlsx|csv|tsv)$').hasMatch(path)) return 'spreadsheet';
  if (RegExp(r'\.(md|markdown|txt|log|json|html|htm)$').hasMatch(path)) {
    return 'text';
  }
  return 'file';
}

String? firstImageAttachment(List<String> attachments) {
  return attachments.where(_isImageAttachment).firstOrNull;
}

List<String> imageAttachmentsFromList(List<String> attachments) {
  return attachments.where(_isImageAttachment).toSet().toList();
}

List<String> imageAttachmentsFromMarkdown(String markdown) {
  return imageAttachmentsFromList(_extractAttachments(markdown));
}

String appendImageOcrResults({
  required String markdown,
  required List<ImageOcrResult> results,
}) {
  final useful = results
      .where((result) => result.text.trim().isNotEmpty)
      .toList();
  if (useful.isEmpty) return markdown;
  final section = StringBuffer('\n\n## 图片 OCR\n\n');
  for (final result in useful) {
    final title = result.title.trim().isEmpty
        ? attachmentDisplayLabel(result.imageUrl)
        : result.title.trim();
    section
      ..writeln('### $title')
      ..writeln()
      ..writeln('[图片链接](${result.imageUrl})')
      ..writeln()
      ..writeln(result.text.trim())
      ..writeln();
  }
  return '${markdown.trimRight()}${section.toString().trimRight()}\n';
}

String appendMediaTranscriptionResults({
  required String markdown,
  required List<MediaTranscriptionResult> results,
}) {
  final useful = results
      .where((result) => result.text.trim().isNotEmpty)
      .toList();
  if (useful.isEmpty) return markdown;
  final groups = <String, List<MediaTranscriptionResult>>{};
  for (final result in useful) {
    final kind = normalizedWorkflowInputKind(result.inputKind);
    groups.putIfAbsent(kind, () => []).add(result);
  }
  final section = StringBuffer();
  for (final entry in groups.entries) {
    final heading = entry.key == 'video' ? '视频转写' : '音频转写';
    section
      ..writeln()
      ..writeln()
      ..writeln('## $heading')
      ..writeln();
    for (final result in entry.value) {
      final title = result.title.trim().isEmpty
          ? attachmentDisplayLabel(result.mediaUrl)
          : result.title.trim();
      final label = entry.key == 'video' ? '视频链接' : '音频链接';
      section
        ..writeln('### $title')
        ..writeln()
        ..writeln('[$label](${result.mediaUrl})')
        ..writeln()
        ..writeln(result.text.trim())
        ..writeln();
    }
  }
  return '${markdown.trimRight()}${section.toString().trimRight()}\n';
}

IconData platformIcon(String source) {
  switch (source) {
    case 'xiaohongshu':
      return Symbols.photo_library;
    case 'wechat_article':
      return Symbols.article;
    case 'zhihu':
      return Symbols.forum;
    case 'douyin':
    case 'bilibili':
      return Symbols.smart_display;
    case 'xiaoyuzhou':
      return Symbols.podcasts;
    case 'file':
      return Symbols.description;
    case 'manual':
      return Symbols.edit_note;
    default:
      return Symbols.notes;
  }
}

bool _isImageAttachment(String item) {
  final path = Uri.tryParse(item)?.path ?? item;
  return RegExp(
    r'\.(png|jpe?g|webp|gif|bmp|heic|heif|avif)$',
    caseSensitive: false,
  ).hasMatch(path);
}

String buildBlankMarkdownNote(String title) {
  return buildMdAllMarkdown(
    title: title,
    sourceUrl: '',
    platform: 'manual',
    author: '',
    content: '',
    summary: '手动新建的 Markdown 笔记。',
    tags: const ['手写笔记'],
    attachments: const [],
  );
}

Future<ImportedDocumentContent> extractMarkdownFromLocalFile(File file) async {
  final extension = p.extension(file.path).toLowerCase();
  final name = p.basename(file.path);
  try {
    if (['.md', '.markdown', '.txt', '.log'].contains(extension)) {
      final text = await _readTextFile(file);
      return ImportedDocumentContent(
        markdownSection: '## $name\n\n${_trimExtracted(text)}',
        tags: const ['文本'],
      );
    }
    if (['.csv', '.tsv'].contains(extension)) {
      final text = await _readTextFile(file);
      return ImportedDocumentContent(
        markdownSection:
            '## $name\n\n${_tabularTextToMarkdown(text, extension == '.tsv' ? '\t' : ',')}',
        tags: const ['表格'],
      );
    }
    if (extension == '.json') {
      final text = await _readTextFile(file);
      final decoded = jsonDecode(text);
      const encoder = JsonEncoder.withIndent('  ');
      return ImportedDocumentContent(
        markdownSection:
            '## $name\n\n```json\n${encoder.convert(decoded)}\n```',
        tags: const ['JSON'],
      );
    }
    if (['.html', '.htm'].contains(extension)) {
      final text = await _readTextFile(file);
      return ImportedDocumentContent(
        markdownSection: '## $name\n\n${_htmlToPlainMarkdown(text)}',
        tags: const ['网页'],
      );
    }
    if (extension == '.docx') {
      return ImportedDocumentContent(
        markdownSection:
            '## $name\n\n${_extractDocxText(await file.readAsBytes())}',
        tags: const ['Word'],
      );
    }
    if (extension == '.xlsx') {
      return ImportedDocumentContent(
        markdownSection:
            '## $name\n\n${_extractXlsxText(await file.readAsBytes())}',
        tags: const ['Excel', '表格'],
      );
    }
    if (extension == '.pdf') {
      final text = _extractPdfText(await file.readAsBytes());
      return ImportedDocumentContent(
        markdownSection:
            '## $name\n\n${text.isEmpty ? 'PDF 已保存为附件；本地粗提取没有识别到可读文本，可继续接入 OCR 或 PDF 解析 API。' : text}',
        tags: const ['PDF'],
      );
    }
    final inputKind = workflowInputKindForFilePath(file.path);
    if (inputKind == 'image') {
      return ImportedDocumentContent(
        markdownSection:
            '## $name\n\n图片已保存为附件；当前未配置可用的 OCR 工作流。可在 API 工作流中添加图片 OCR 模板后重新处理。',
        tags: const ['图片', 'OCR', '待处理'],
      );
    }
    if (inputKind == 'audio') {
      return ImportedDocumentContent(
        markdownSection:
            '## $name\n\n音频已保存为附件；当前未配置可用的语音转文字工作流。可在 API 工作流中添加音频转写模板后重新处理。',
        tags: const ['音频', '转写', '待处理'],
      );
    }
    if (inputKind == 'video') {
      return ImportedDocumentContent(
        markdownSection:
            '## $name\n\n视频已保存为附件；当前未配置可用的视频转文字工作流。可先提取音频或接入视频转写 API 后重新处理。',
        tags: const ['视频', '转写', '待处理'],
      );
    }
  } catch (error) {
    return ImportedDocumentContent(
      markdownSection: '## $name\n\n文件已保存为附件；本地解析失败：$error',
      tags: const ['待处理'],
    );
  }
  return ImportedDocumentContent(
    markdownSection: '## $name\n\n文件已保存为附件；当前格式暂未配置本地正文抽取。',
    tags: const ['待处理'],
  );
}

Future<List<int>> createVaultBackupArchive(Directory root) async {
  final archive = Archive();
  if (!root.existsSync()) return ZipEncoder().encode(archive);
  final entities = root.listSync(recursive: true).whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final file in entities) {
    final relative = p.relative(file.path, from: root.path);
    if (!shouldIncludeVaultBackupPath(relative)) {
      continue;
    }
    final bytes = await file.readAsBytes();
    archive.addFile(ArchiveFile(relative, bytes.length, bytes));
  }
  return ZipEncoder().encode(archive);
}

Future<File> createLocalVaultBackupFile(Directory root, {DateTime? now}) async {
  final bytes = await createVaultBackupArchive(root);
  final backupDir = Directory(p.join(root.path, 'Backups'));
  await backupDir.create(recursive: true);
  final file = File(
    p.join(
      backupDir.path,
      'mdAll-vault-${DateFormat('yyyyMMdd-HHmmss').format(now ?? DateTime.now())}.zip',
    ),
  );
  final target = uniqueFileCandidate(file);
  await target.writeAsBytes(bytes, flush: true);
  return target;
}

String latestVaultBackupSummary(Directory root) {
  final latest = latestVaultBackupFile(root);
  if (latest == null) return '尚未生成备份';
  final modified = DateFormat('MM-dd HH:mm').format(latest.lastModifiedSync());
  return '最近备份：${p.basename(latest.path)} · ${_formatFileSize(latest.lengthSync())} · $modified';
}

File? latestVaultBackupFile(Directory root) {
  final backupDir = Directory(p.join(root.path, 'Backups'));
  if (!backupDir.existsSync()) return null;
  final files =
      backupDir
          .listSync()
          .whereType<File>()
          .where((file) => p.extension(file.path).toLowerCase() == '.zip')
          .toList()
        ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
  return files.isEmpty ? null : files.first;
}

bool isHttpBackupUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  return uri != null &&
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      uri.host.trim().isNotEmpty;
}

String preferredBackupImportUrl(String? lastRemoteBackupUrl) {
  final value = lastRemoteBackupUrl?.trim() ?? '';
  return isHttpBackupUrl(value) ? value : '';
}

String _formatFileSize(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  return '$bytes B';
}

String s3ObjectName({
  required String folder,
  required String fileName,
  required String id,
  required DateTime now,
}) {
  final cleanFolder = folder
      .split('/')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .join('/');
  final prefix = cleanFolder.isEmpty ? 'mdall' : cleanFolder;
  return '$prefix/${DateFormat('yyyy/MM/dd').format(now)}/$id-$fileName';
}

Future<int> restoreVaultBackupArchive(Directory root, List<int> bytes) async {
  final archive = ZipDecoder().decodeBytes(bytes);
  var restored = 0;
  await root.create(recursive: true);
  for (final entry in archive.files) {
    if (!entry.isFile) continue;
    final normalized = p.normalize(entry.name).replaceAll('\\', '/');
    if (!shouldIncludeVaultBackupPath(normalized)) {
      continue;
    }
    final target = File(p.join(root.path, normalized));
    await target.parent.create(recursive: true);
    await target.writeAsBytes(entry.content, flush: true);
    restored += 1;
  }
  return restored;
}

bool shouldIncludeVaultBackupPath(String relativePath) {
  final normalized = p.normalize(relativePath).replaceAll('\\', '/');
  if (normalized.startsWith('/')) return false;
  final parts = p
      .split(normalized)
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.isEmpty || parts.contains('..')) return false;
  if (parts.first == 'Backups') return false;
  return parts.every((part) => !part.startsWith('.'));
}

Future<String> _readTextFile(File file) async {
  final bytes = await file.readAsBytes();
  if (bytes.length > 2 * 1024 * 1024) {
    return utf8.decode(
      bytes.take(2 * 1024 * 1024).toList(),
      allowMalformed: true,
    );
  }
  return utf8.decode(bytes, allowMalformed: true);
}

String _trimExtracted(String text) {
  final cleaned = text.replaceAll('\r\n', '\n').trim();
  if (cleaned.length <= 12000) return cleaned;
  return '${cleaned.substring(0, 12000)}\n\n> 内容较长，已保留前 12000 字。原文件已作为附件保存。';
}

String _tabularTextToMarkdown(String text, String separator) {
  final rows = text
      .split(RegExp(r'\r?\n'))
      .where((line) => line.trim().isNotEmpty)
      .take(40)
      .map((line) => line.split(separator).map(_escapeTableCell).toList())
      .toList();
  if (rows.isEmpty) return '表格为空。';
  final width = rows
      .map((row) => row.length)
      .fold<int>(0, (a, b) => a > b ? a : b);
  final padded = rows
      .map((row) => [...row, ...List.filled(width - row.length, '')])
      .toList();
  final header = padded.first;
  final body = padded.skip(1);
  return [
    '| ${header.join(' | ')} |',
    '| ${List.filled(width, '---').join(' | ')} |',
    for (final row in body) '| ${row.join(' | ')} |',
  ].join('\n');
}

String _escapeTableCell(String value) =>
    value.trim().replaceAll('|', r'\|').replaceAll('\n', ' ');

String _htmlToPlainMarkdown(String html) {
  final withoutScripts = html
      .replaceAll(
        RegExp(r'<script[\s\S]*?</script>', caseSensitive: false),
        ' ',
      )
      .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), ' ');
  final withMarkdown = withoutScripts
      .replaceAllMapped(RegExp(r'<img\b([^>]*)>', caseSensitive: false), (
        match,
      ) {
        final attrs = match.group(1) ?? '';
        final src = _attributeValue(attrs, 'src')?.trim();
        if (src == null || src.isEmpty) return ' ';
        final alt = _stripHtml(
          _decodeHtmlEntities(_attributeValue(attrs, 'alt') ?? ''),
        ).trim();
        return '\n\n![${alt.replaceAll('[', r'\[').replaceAll(']', r'\]')}](${_decodeHtmlEntities(src)})\n\n';
      })
      .replaceAllMapped(
        RegExp(r'<a\b([^>]*)>([\s\S]*?)</a>', caseSensitive: false),
        (match) {
          final attrs = match.group(1) ?? '';
          final href = _attributeValue(attrs, 'href')?.trim();
          final label = _stripHtml(
            _decodeHtmlEntities(match.group(2) ?? ''),
          ).replaceAll(RegExp(r'\s+'), ' ').trim();
          if (href == null || href.isEmpty) return label;
          if (label.isEmpty) return _decodeHtmlEntities(href);
          return '[$label](${_decodeHtmlEntities(href)})';
        },
      )
      .replaceAllMapped(
        RegExp(r'<h([1-6])[^>]*>([\s\S]*?)</h\1>', caseSensitive: false),
        (match) {
          final level = int.tryParse(match.group(1) ?? '2') ?? 2;
          final text = _stripHtml(
            _decodeHtmlEntities(match.group(2) ?? ''),
          ).replaceAll(RegExp(r'\s+'), ' ').trim();
          if (text.isEmpty) return '';
          return '\n\n${'#' * level} $text\n\n';
        },
      )
      .replaceAllMapped(
        RegExp(r'<li[^>]*>([\s\S]*?)</li>', caseSensitive: false),
        (match) {
          final text = _stripHtml(
            _decodeHtmlEntities(match.group(1) ?? ''),
          ).replaceAll(RegExp(r'\s+'), ' ').trim();
          if (text.isEmpty) return '';
          return '\n- $text';
        },
      )
      .replaceAllMapped(
        RegExp(
          r'<blockquote[^>]*>([\s\S]*?)</blockquote>',
          caseSensitive: false,
        ),
        (match) {
          final text = _stripHtml(
            _decodeHtmlEntities(match.group(1) ?? ''),
          ).replaceAll(RegExp(r'\s+'), ' ').trim();
          if (text.isEmpty) return '';
          return '\n\n${text.split('\n').map((line) => '> $line').join('\n')}\n\n';
        },
      );
  final withBreaks = withMarkdown
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(
        RegExp(
          r'</(p|div|section|article|main|header|footer|tr|table|ul|ol)>',
          caseSensitive: false,
        ),
        '\n\n',
      );
  final text = withBreaks
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .split('\n')
      .map(
        (line) => _decodeHtmlEntities(
          line,
        ).replaceAll(RegExp(r'[ \t]+'), ' ').trimRight(),
      )
      .join('\n')
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .replaceAll(RegExp(r'\n\s+\n'), '\n\n')
      .trim();
  return _trimExtracted(text);
}

bool _looksLikeHtmlContent(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return false;
  return RegExp(
    r'<\s*(?:!doctype|html|head|body|article|main|section|div|p|br|h[1-6]|ul|ol|li|blockquote|table|thead|tbody|tr|td|th|img|a)\b',
    caseSensitive: false,
  ).hasMatch(trimmed);
}

String _markdownFromApiText(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return '';
  if (!_looksLikeHtmlContent(trimmed)) return trimmed;
  return _htmlToPlainMarkdown(trimmed);
}

WebClipContent webClipContentFromHtml({
  required String url,
  required String html,
}) {
  final title =
      _htmlAttribute(html, 'meta', 'property', 'og:title', 'content') ??
      _htmlAttribute(html, 'meta', 'name', 'twitter:title', 'content') ??
      RegExp(
        r'<title[^>]*>([\s\S]*?)</title>',
        caseSensitive: false,
      ).firstMatch(html)?.group(1) ??
      RegExp(
        r'<h1[^>]*>([\s\S]*?)</h1>',
        caseSensitive: false,
      ).firstMatch(html)?.group(1) ??
      _titleFromText(url);
  final image =
      _htmlAttribute(html, 'meta', 'property', 'og:image', 'content') ??
      _htmlAttribute(html, 'meta', 'name', 'twitter:image', 'content') ??
      _htmlAttribute(html, 'img', 'src', null, 'src');
  final resolvedImage = image == null
      ? null
      : Uri.tryParse(url)?.resolve(_decodeHtmlEntities(image)).toString();
  final content = _htmlToPlainMarkdown(html);
  return WebClipContent(
    title: _stripHtml(_decodeHtmlEntities(title)).trim(),
    content: content,
    attachments: [
      if (resolvedImage != null && resolvedImage.trim().isNotEmpty)
        resolvedImage,
    ],
  );
}

String? _htmlAttribute(
  String html,
  String tag,
  String matchAttribute,
  String? matchValue,
  String valueAttribute,
) {
  for (final match in RegExp(
    '<$tag\\b([^>]*)>',
    caseSensitive: false,
  ).allMatches(html)) {
    final attrs = match.group(1) ?? '';
    if (matchValue != null) {
      final actual = _attributeValue(attrs, matchAttribute);
      if (actual == null || actual.toLowerCase() != matchValue.toLowerCase()) {
        continue;
      }
    } else if (_attributeValue(attrs, matchAttribute) == null) {
      continue;
    }
    final value = _attributeValue(attrs, valueAttribute);
    if (value != null && value.trim().isNotEmpty) return value;
  }
  return null;
}

String? _attributeValue(String attrs, String name) {
  final escapedName = RegExp.escape(name);
  return RegExp(
        "$escapedName\\s*=\\s*([\"'])(.*?)\\1",
        caseSensitive: false,
      ).firstMatch(attrs)?.group(2) ??
      RegExp(
        '$escapedName\\s*=\\s*([^\\s>]+)',
        caseSensitive: false,
      ).firstMatch(attrs)?.group(1);
}

String _stripHtml(String html) => html.replaceAll(RegExp(r'<[^>]+>'), ' ');

String _decodeHtmlEntities(String text) {
  return text
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'");
}

String _extractDocxText(List<int> bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  final document = archive.files
      .where((file) => file.name == 'word/document.xml')
      .cast<ArchiveFile>()
      .firstOrNull;
  if (document == null) return 'Word 文档结构中没有找到 document.xml。';
  final xml = XmlDocument.parse(utf8.decode(document.content as List<int>));
  final paragraphs = <String>[];
  for (final paragraph in xml.findAllElements('w:p')) {
    final text = paragraph
        .findAllElements('w:t')
        .map((node) => node.innerText)
        .join();
    if (text.trim().isNotEmpty) paragraphs.add(text.trim());
  }
  return _trimExtracted(paragraphs.join('\n\n'));
}

String _extractXlsxText(List<int> bytes) {
  final archive = ZipDecoder().decodeBytes(bytes);
  final shared = <String>[];
  final sharedFile = archive.files
      .where((file) => file.name == 'xl/sharedStrings.xml')
      .cast<ArchiveFile>()
      .firstOrNull;
  if (sharedFile != null) {
    final xml = XmlDocument.parse(utf8.decode(sharedFile.content as List<int>));
    for (final item in xml.findAllElements('si')) {
      shared.add(
        item.findAllElements('t').map((node) => node.innerText).join(),
      );
    }
  }

  final sheetFiles = archive.files
      .where(
        (file) => RegExp(r'^xl/worksheets/sheet\d+\.xml$').hasMatch(file.name),
      )
      .cast<ArchiveFile>()
      .take(4);
  final sections = <String>[];
  var sheetIndex = 1;
  for (final sheet in sheetFiles) {
    final xml = XmlDocument.parse(utf8.decode(sheet.content as List<int>));
    final rows = <List<String>>[];
    for (final row in xml.findAllElements('row').take(40)) {
      final cells = <String>[];
      for (final cell in row.findElements('c').take(12)) {
        cells.add(_xlsxCellText(cell, shared));
      }
      if (cells.any((cell) => cell.trim().isNotEmpty)) rows.add(cells);
    }
    if (rows.isNotEmpty) {
      sections.add('### Sheet $sheetIndex\n\n${_rowsToMarkdownTable(rows)}');
    }
    sheetIndex += 1;
  }
  return sections.isEmpty ? 'Excel 中没有识别到可读单元格。' : sections.join('\n\n');
}

String _xlsxCellText(XmlElement cell, List<String> shared) {
  final type = cell.getAttribute('t');
  if (type == 'inlineStr') {
    return cell.findAllElements('t').map((node) => node.innerText).join();
  }
  final raw = cell.findElements('v').firstOrNull?.innerText ?? '';
  if (type == 's') {
    final index = int.tryParse(raw);
    return index == null || index >= shared.length ? raw : shared[index];
  }
  if (type == 'b') {
    return raw == '1' ? 'TRUE' : 'FALSE';
  }
  return raw;
}

String _rowsToMarkdownTable(List<List<String>> rows) {
  final width = rows
      .map((row) => row.length)
      .fold<int>(0, (a, b) => a > b ? a : b);
  final padded = rows
      .map(
        (row) => [
          ...row.map(_escapeTableCell),
          ...List.filled(width - row.length, ''),
        ],
      )
      .toList();
  final header = padded.first;
  return [
    '| ${header.join(' | ')} |',
    '| ${List.filled(width, '---').join(' | ')} |',
    for (final row in padded.skip(1)) '| ${row.join(' | ')} |',
  ].join('\n');
}

String _extractPdfText(List<int> bytes) {
  final source = latin1.decode(bytes, allowInvalid: true);
  final chunks = <String>[];
  for (final match in RegExp(
    r'(<<[\s\S]{0,600}?>>\s*)?stream\r?\n([\s\S]*?)\r?\nendstream',
  ).allMatches(source).take(80)) {
    final header = match.group(1) ?? '';
    final stream = match.group(2) ?? '';
    String content = stream;
    if (header.contains('/FlateDecode')) {
      try {
        content = latin1.decode(
          zlib.decode(latin1.encode(stream)),
          allowInvalid: true,
        );
      } catch (_) {
        continue;
      }
    }
    chunks.addAll(_pdfTextOperators(content));
  }
  if (chunks.isEmpty) {
    chunks.addAll(_pdfTextOperators(source));
  }
  return _trimExtracted(
    chunks.join(' ').replaceAll(RegExp(r'\s+'), ' ').trim(),
  );
}

List<String> _pdfTextOperators(String content) {
  final result = <String>[];
  for (final match in RegExp(r'\((([^\\)]|\\.)*)\)\s*Tj').allMatches(content)) {
    result.add(_decodePdfLiteral(match.group(1) ?? ''));
  }
  for (final match in RegExp(
    r'\[((?:\s*\((?:[^\\)]|\\.)*\)\s*-?\d*\.?\d*)+)\]\s*TJ',
  ).allMatches(content)) {
    final array = match.group(1) ?? '';
    for (final item in RegExp(r'\((([^\\)]|\\.)*)\)').allMatches(array)) {
      result.add(_decodePdfLiteral(item.group(1) ?? ''));
    }
  }
  return result.where((item) => item.trim().isNotEmpty).toList();
}

String _decodePdfLiteral(String value) {
  return value
      .replaceAll(r'\(', '(')
      .replaceAll(r'\)', ')')
      .replaceAll(r'\\', r'\')
      .replaceAll(r'\n', '\n')
      .replaceAll(r'\r', '\n')
      .replaceAll(r'\t', '\t')
      .trim();
}

String _extractTitle(String markdown, String fallback) {
  return markdownTitleForShare(markdown, fallback);
}

List<CaptureItem> filterCaptureItems(
  List<CaptureItem> items,
  String query, {
  InboxFilter filter = const InboxFilter(),
}) {
  final terms = query
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .map((term) => term.trim())
      .where((term) => term.isNotEmpty)
      .toList();
  return items
      .where(
        (item) =>
            _matchesInboxFilter(item, filter) &&
            terms.every((term) => _captureSearchText(item).contains(term)),
      )
      .toList();
}

bool _matchesInboxFilter(CaptureItem item, InboxFilter filter) {
  final statusText = item.status.toLowerCase();
  switch (filter.status) {
    case InboxStatusFilter.all:
      break;
    case InboxStatusFilter.pending:
      if (!item.status.contains('待确认') &&
          !item.status.contains('待写入') &&
          !item.status.contains('待整理')) {
        return false;
      }
    case InboxStatusFilter.processing:
      if (!item.status.contains('处理') &&
          !item.status.contains('运行') &&
          !statusText.contains('running')) {
        return false;
      }
    case InboxStatusFilter.saved:
      if (!item.status.contains('已保存') && !statusText.contains('saved')) {
        return false;
      }
  }
  if (filter.source.trim().isNotEmpty &&
      !_filterTextMatches(item.source, filter.source)) {
    return false;
  }
  if (filter.folder.trim().isNotEmpty &&
      !_itemFolderMatches(item, filter.folder)) {
    return false;
  }
  if (filter.tag.trim().isNotEmpty &&
      !item.tags.any((tag) => _filterTextMatches(tag, filter.tag))) {
    return false;
  }
  if (filter.todayOnly && !_isSameLocalDate(item.createdAt, DateTime.now())) {
    return false;
  }
  if (filter.starredOnly &&
      !item.tags.any((tag) => _filterTextMatches(tag, '星标'))) {
    return false;
  }
  return true;
}

bool _filterTextMatches(String value, String filter) {
  final valueAliases = sourceFilterAliases(value);
  final filterAliases = sourceFilterAliases(filter);
  return valueAliases.any(
    (valueAlias) => filterAliases.any(
      (filterAlias) =>
          valueAlias.contains(filterAlias) || filterAlias.contains(valueAlias),
    ),
  );
}

Set<String> sourceFilterAliases(String input) {
  final raw = input.trim().toLowerCase();
  final aliases = <String>{if (raw.isNotEmpty) raw};
  final brand = platformBrandFromSource(input);
  if (brand != null) {
    aliases.addAll(switch (brand) {
      PlatformBrand.xiaohongshu => {'xiaohongshu', 'xhs', '小红书', '小紅書'},
      PlatformBrand.wechat => {
        'wechat',
        'weixin',
        'wechat_article',
        'mp.weixin.qq.com',
        '微信',
        '公众号',
        '公眾號',
      },
      PlatformBrand.zhihu => {'zhihu', '知乎'},
      PlatformBrand.douyin => {'douyin', '抖音'},
      PlatformBrand.bilibili => {'bilibili', 'b23.tv', '哔哩哔哩', 'b站'},
      PlatformBrand.douban => {'douban', '豆瓣'},
      PlatformBrand.weibo => {'weibo', '微博'},
    });
  }
  if (raw.contains('xiaoyuzhou') || raw.contains('小宇宙')) {
    aliases.addAll({'xiaoyuzhou', 'xiaoyuzhoufm', '小宇宙'});
  }
  if (raw == 'web' || raw.contains('网页') || raw.contains('webclip')) {
    aliases.addAll({'web', '网页', '網頁', '网页剪藏', 'webclip'});
  }
  final displayName = platformDisplayName(input);
  if (displayName != '内容') {
    aliases.add(displayName.toLowerCase());
  }
  return aliases.where((alias) => alias.trim().isNotEmpty).toSet();
}

bool _itemFolderMatches(CaptureItem item, String folder) {
  final normalized = folder.trim().toLowerCase();
  final pathParts = item.path
      .split(RegExp(r'[/\\]+'))
      .map((part) => part.trim().toLowerCase())
      .where((part) => part.isNotEmpty)
      .toList();
  return pathParts.contains(normalized) ||
      (noteMetadataFromMarkdown(
        item.markdown,
        fallback: item,
      ).folder).toLowerCase().split(RegExp(r'[/\\]+')).contains(normalized);
}

bool _isSameLocalDate(DateTime a, DateTime b) {
  final left = a.toLocal();
  final right = b.toLocal();
  return left.year == right.year &&
      left.month == right.month &&
      left.day == right.day;
}

CaptureItem selectedCaptureItem(
  List<CaptureItem> items,
  String? preferredPath,
) {
  if (items.isEmpty) {
    throw ArgumentError.value(items, 'items', 'must not be empty');
  }
  if (preferredPath != null && preferredPath.trim().isNotEmpty) {
    for (final item in items) {
      if (item.path == preferredPath) return item;
    }
  }
  return items.first;
}

String _captureSearchText(CaptureItem item) {
  return [
    item.title,
    item.source,
    item.summary,
    item.markdown,
    ...item.tags,
    ...item.attachments,
    ...item.attachments.map(attachmentDisplayLabel),
    item.path,
  ].join('\n').toLowerCase();
}

String markdownPreviewBody(String markdown) {
  final match = markdownFrontmatterMatch(markdown);
  if (match == null) return markdown;
  final body = markdown.substring(match.end).trimLeft();
  return body.isEmpty ? markdown : body;
}

RegExpMatch? markdownFrontmatterMatch(String markdown) {
  return RegExp(r'^---\s*\n[\s\S]*?\n---\s*\n?').firstMatch(markdown);
}

String replaceMarkdownBody(String markdown, String body) {
  final match = markdownFrontmatterMatch(markdown);
  if (match == null) return body;
  final frontmatter = markdown.substring(0, match.end).trimRight();
  return '$frontmatter\n\n${body.trimLeft()}';
}

List<MarkdownVisualBlock> parseMarkdownVisualBlocks(String markdown) {
  if (markdown.trim().isEmpty) return const [];
  final lines = markdown.split('\n');
  final offsets = <int>[];
  var offset = 0;
  for (final line in lines) {
    offsets.add(offset);
    offset += line.length + 1;
  }
  final blocks = <MarkdownVisualBlock>[];
  var index = 0;
  while (index < lines.length) {
    while (index < lines.length && lines[index].trim().isEmpty) {
      index += 1;
    }
    if (index >= lines.length) break;
    final startLine = index;
    final line = lines[index];
    final trimmed = line.trimRight();
    var kind = markdownVisualBlockKindForLine(line);
    var headingLevel = 0;
    if (kind == MarkdownVisualBlockKind.heading) {
      headingLevel =
          RegExp(
            r'^(#{1,6})\s+',
          ).firstMatch(line.trimLeft())?.group(1)?.length ??
          1;
      index += 1;
    } else if (kind == MarkdownVisualBlockKind.code) {
      index += 1;
      while (index < lines.length &&
          !lines[index].trimLeft().startsWith('```')) {
        index += 1;
      }
      if (index < lines.length) index += 1;
    } else if (kind == MarkdownVisualBlockKind.list ||
        kind == MarkdownVisualBlockKind.quote ||
        kind == MarkdownVisualBlockKind.table) {
      index += 1;
      while (index < lines.length &&
          lines[index].trim().isNotEmpty &&
          markdownVisualBlockKindForLine(lines[index]) == kind) {
        index += 1;
      }
    } else if (kind == MarkdownVisualBlockKind.horizontalRule ||
        kind == MarkdownVisualBlockKind.image) {
      index += 1;
    } else {
      index += 1;
      while (index < lines.length && lines[index].trim().isNotEmpty) {
        final nextKind = markdownVisualBlockKindForLine(lines[index]);
        if (nextKind != MarkdownVisualBlockKind.paragraph) break;
        index += 1;
      }
      kind = trimmed.isEmpty ? MarkdownVisualBlockKind.paragraph : kind;
    }
    final endLine = index - 1;
    final start = offsets[startLine];
    final end = endLine + 1 < offsets.length
        ? offsets[endLine + 1] - 1
        : markdown.length;
    blocks.add(
      MarkdownVisualBlock(
        kind: kind,
        markdown: markdown.substring(start, end).trimRight(),
        start: start,
        end: end,
        headingLevel: headingLevel,
      ),
    );
  }
  return blocks;
}

MarkdownVisualBlockKind markdownVisualBlockKindForLine(String line) {
  final trimmed = line.trimLeft();
  if (RegExp(r'^#{1,6}\s+').hasMatch(trimmed)) {
    return MarkdownVisualBlockKind.heading;
  }
  if (trimmed.startsWith('```')) return MarkdownVisualBlockKind.code;
  if (RegExp(r'^([-*+]|\d+\.)\s+').hasMatch(trimmed)) {
    return MarkdownVisualBlockKind.list;
  }
  if (trimmed.startsWith('>')) return MarkdownVisualBlockKind.quote;
  if (RegExp(r'^\|.*\|$').hasMatch(trimmed)) {
    return MarkdownVisualBlockKind.table;
  }
  if (RegExp(r'^!\[[^\]]*\]\([^)]+\)').hasMatch(trimmed)) {
    return MarkdownVisualBlockKind.image;
  }
  if (RegExp(r'^(-{3,}|\*{3,}|_{3,})$').hasMatch(trimmed.trim())) {
    return MarkdownVisualBlockKind.horizontalRule;
  }
  return MarkdownVisualBlockKind.paragraph;
}

MarkdownHeadingModel? parseMarkdownHeading(String markdown) {
  final match = RegExp(
    r'^\s*(#{1,6})\s+(.+?)\s*$',
  ).firstMatch(markdown.trimRight());
  if (match == null) return null;
  return MarkdownHeadingModel(
    level: match.group(1)!.length,
    text: match.group(2)!.trim(),
  );
}

MarkdownQuoteModel? parseMarkdownQuote(String markdown) {
  final lines = markdown.split(RegExp(r'\r?\n'));
  if (lines.isEmpty) return null;
  final quoteLines = <String>[];
  for (final line in lines) {
    if (line.trim().isEmpty) {
      quoteLines.add('');
      continue;
    }
    final match = RegExp(r'^\s*>\s?(.*)$').firstMatch(line);
    if (match == null) return null;
    quoteLines.add(match.group(1) ?? '');
  }
  return MarkdownQuoteModel(text: quoteLines.join('\n').trimRight());
}

MarkdownCodeBlockModel? parseMarkdownCodeBlock(String markdown) {
  final match = RegExp(
    r'^```([^\n`]*)\n?([\s\S]*?)\n?```$',
  ).firstMatch(markdown.trimRight());
  if (match == null) return null;
  return MarkdownCodeBlockModel(
    language: (match.group(1) ?? '').trim(),
    code: (match.group(2) ?? '').trimRight(),
  );
}

String? firstMarkdownImageUrl(String markdown) {
  return parseMarkdownImage(markdown)?.url;
}

String? markdownImageAltText(String markdown) {
  final alt = parseMarkdownImage(markdown)?.alt.trim();
  return alt == null || alt.isEmpty ? null : alt;
}

MarkdownImageModel? parseMarkdownImage(String markdown) {
  final match = RegExp(
    r'^!\[((?:[^\]\\]|\\.)*)\]\(([^)\s]+)(?:\s+"[^"]*")?\)\s*$',
  ).firstMatch(markdown.trim());
  if (match == null) return null;
  return MarkdownImageModel(
    alt: (match.group(1) ?? '').replaceAll(r'\]', ']'),
    url: (match.group(2) ?? '').trim(),
  );
}

List<MarkdownTaskListItem>? parseMarkdownTaskList(String markdown) {
  final lines = markdown.split(RegExp(r'\r?\n'));
  final items = <MarkdownTaskListItem>[];
  final pattern = RegExp(r'^(\s*[-*+]\s+)\[([ xX])\]\s+(.*)$');
  for (final line in lines) {
    if (line.trim().isEmpty) continue;
    final match = pattern.firstMatch(line);
    if (match == null) return null;
    items.add(
      MarkdownTaskListItem(
        prefix: match.group(1)!,
        checked: match.group(2)!.toLowerCase() == 'x',
        text: match.group(3)!,
      ),
    );
  }
  return items.isEmpty ? null : items;
}

String toggleMarkdownTaskListItem(String markdown, int itemIndex) {
  final lines = markdown.split(RegExp(r'\r?\n'));
  final items = parseMarkdownTaskList(markdown);
  if (items == null || itemIndex < 0 || itemIndex >= items.length) {
    return markdown;
  }
  var taskCursor = -1;
  final nextLines = <String>[];
  for (final line in lines) {
    if (line.trim().isEmpty) {
      nextLines.add(line);
      continue;
    }
    taskCursor += 1;
    final item = items[taskCursor];
    nextLines.add(
      item.toMarkdown(
        checkedOverride: taskCursor == itemIndex ? !item.checked : item.checked,
      ),
    );
  }
  return nextLines.join('\n');
}

MarkdownListModel? parseMarkdownList(String markdown) {
  if (parseMarkdownTaskList(markdown) != null) return null;
  final lines = markdown
      .split(RegExp(r'\r?\n'))
      .where((line) => line.trim().isNotEmpty)
      .toList();
  if (lines.isEmpty) return null;
  bool? ordered;
  final items = <String>[];
  for (final line in lines) {
    final bullet = RegExp(r'^\s*[-*+]\s+(.*)$').firstMatch(line);
    final numbered = RegExp(r'^\s*\d+\.\s+(.*)$').firstMatch(line);
    if (bullet == null && numbered == null) return null;
    final lineOrdered = numbered != null;
    ordered ??= lineOrdered;
    if (ordered != lineOrdered) return null;
    items.add((numbered ?? bullet)!.group(1)!.trim());
  }
  return MarkdownListModel(ordered: ordered ?? false, items: items);
}

MarkdownTableModel? parseMarkdownTable(String markdown) {
  final lines = markdown
      .split(RegExp(r'\r?\n'))
      .map((line) => line.trim())
      .where((line) => line.isNotEmpty)
      .toList();
  if (lines.length < 2) return null;
  if (!isMarkdownTableSeparator(lines[1])) return null;
  final rows = <List<String>>[
    markdownTableLineCells(lines.first),
    for (final line in lines.skip(2)) markdownTableLineCells(line),
  ];
  if (rows.first.isEmpty) return null;
  return MarkdownTableModel(
    rows: normalizedMarkdownTableRows(MarkdownTableModel(rows: rows)),
  );
}

bool isMarkdownTableSeparator(String line) {
  final cells = markdownTableLineCells(line);
  if (cells.isEmpty) return false;
  return cells.every((cell) => RegExp(r'^:?-{3,}:?$').hasMatch(cell.trim()));
}

List<String> markdownTableLineCells(String line) {
  var text = line.trim();
  if (text.startsWith('|')) text = text.substring(1);
  if (text.endsWith('|')) text = text.substring(0, text.length - 1);
  final cells = <String>[];
  final buffer = StringBuffer();
  var escaping = false;
  for (final char in text.characters) {
    if (escaping) {
      buffer.write(char);
      escaping = false;
      continue;
    }
    if (char == '\\') {
      escaping = true;
      continue;
    }
    if (char == '|') {
      cells.add(buffer.toString().trim());
      buffer.clear();
      continue;
    }
    buffer.write(char);
  }
  if (escaping) buffer.write('\\');
  cells.add(buffer.toString().trim());
  return cells;
}

List<List<String>> normalizedMarkdownTableRows(MarkdownTableModel table) {
  final width = table.columnCount;
  if (width == 0) return const [];
  return table.rows
      .map((row) => [...row, ...List.filled(width - row.length, '')])
      .toList();
}

MarkdownTableModel markdownTableAddRow(MarkdownTableModel table) {
  final rows = normalizedMarkdownTableRows(table);
  final width = rows.isEmpty ? 2 : rows.first.length;
  if (rows.isEmpty) {
    return MarkdownTableModel(
      rows: [
        List.generate(width, (index) => '列 ${index + 1}'),
        List.filled(width, ''),
      ],
    );
  }
  return MarkdownTableModel(rows: [...rows, List.filled(width, '')]);
}

MarkdownTableModel markdownTableAddColumn(MarkdownTableModel table) {
  final rows = normalizedMarkdownTableRows(table);
  if (rows.isEmpty) {
    return const MarkdownTableModel(
      rows: [
        ['列 1', '列 2'],
        ['', ''],
      ],
    );
  }
  return MarkdownTableModel(
    rows: [
      for (var rowIndex = 0; rowIndex < rows.length; rowIndex += 1)
        [
          ...rows[rowIndex],
          rowIndex == 0 ? '列 ${rows[rowIndex].length + 1}' : '',
        ],
    ],
  );
}

MarkdownTableModel markdownTableRemoveLastRow(MarkdownTableModel table) {
  final rows = normalizedMarkdownTableRows(table);
  if (rows.length <= 1) return MarkdownTableModel(rows: rows);
  return MarkdownTableModel(rows: rows.take(rows.length - 1).toList());
}

MarkdownTableModel markdownTableRemoveLastColumn(MarkdownTableModel table) {
  final rows = normalizedMarkdownTableRows(table);
  if (rows.isEmpty || rows.first.length <= 1) {
    return MarkdownTableModel(rows: rows);
  }
  return MarkdownTableModel(
    rows: [for (final row in rows) row.take(row.length - 1).toList()],
  );
}

String markdownTableToMarkdown(MarkdownTableModel table) {
  final rows = normalizedMarkdownTableRows(table);
  if (rows.isEmpty) return '';
  final width = rows.first.length;
  return [
    '| ${rows.first.map(_escapeTableCell).join(' | ')} |',
    '| ${List.filled(width, '---').join(' | ')} |',
    for (final row in rows.skip(1))
      '| ${row.map(_escapeTableCell).join(' | ')} |',
  ].join('\n');
}

NoteMetadata noteMetadataFromMarkdown(
  String markdown, {
  CaptureItem? fallback,
}) {
  final body = markdownPreviewBody(markdown);
  final title = _extractTitle(markdown, fallback?.title ?? '未命名笔记');
  final summary =
      _frontmatterValue(markdown, 'summary') ??
      _extractSection(markdown, 'AI 摘要') ??
      fallback?.summary ??
      firstReadableMarkdownLine(body);
  final sourceUrl = _frontmatterValue(markdown, 'source_url') ?? '';
  final platform =
      _frontmatterValue(markdown, 'source_platform') ??
      fallback?.source ??
      (sourceUrl.isEmpty ? 'manual' : platformFromUrl(sourceUrl));
  final tags = frontmatterTags(markdown).isNotEmpty
      ? frontmatterTags(markdown)
      : fallback?.tags ?? const <String>[];
  final attachments = _extractAttachments(markdown).isNotEmpty
      ? _extractAttachments(markdown)
      : fallback?.attachments ?? const <String>[];
  return NoteMetadata(
    title: title,
    author: _frontmatterValue(markdown, 'author') ?? '',
    sourceUrl: sourceUrl,
    platform: platform,
    folder: fallback == null ? '' : compactFolderLabel(fallback.path),
    summary: summary,
    tags: tags,
    attachments: attachments,
    createdAt:
        parseFrontmatterDate(_frontmatterValue(markdown, 'created_at')) ??
        fallback?.createdAt,
  );
}

String firstReadableMarkdownLine(String markdown) {
  for (final line in markdown.split(RegExp(r'\r?\n'))) {
    final trimmed = line
        .replaceFirst(RegExp(r'^#{1,6}\s+'), '')
        .replaceFirst(RegExp(r'^[-*+]\s+'), '')
        .trim();
    if (trimmed.isNotEmpty &&
        !trimmed.startsWith('![') &&
        !trimmed.startsWith('```')) {
      return trimmed.characters.length > 160
          ? '${trimmed.characters.take(160)}...'
          : trimmed;
    }
  }
  return '';
}

List<String> frontmatterTags(String markdown) {
  final inline = RegExp(
    r'^tags:\s*\[(.*?)\]',
    multiLine: true,
    dotAll: true,
  ).firstMatch(markdown)?.group(1);
  if (inline == null) return const [];
  return inline
      .split(',')
      .map((tag) => tag.replaceAll('"', '').replaceAll("'", '').trim())
      .where((tag) => tag.isNotEmpty)
      .toList();
}

DateTime? parseFrontmatterDate(String? value) {
  if (value == null || value.trim().isEmpty) return null;
  return DateTime.tryParse(value.trim().replaceAll('"', ''));
}

String compactFolderLabel(String filePath) {
  final parent = p.dirname(filePath);
  final parts = p.split(parent).where((part) => part.isNotEmpty).toList();
  if (parts.isEmpty) return '';
  return parts.length <= 2
      ? parts.join('/')
      : parts.sublist(parts.length - 2).join('/');
}

const int markdownPreviewDisplayLimit = 60000;

String markdownPreviewDisplayBody(String markdown) {
  final body = markdownPreviewBody(markdown);
  if (body.characters.length <= markdownPreviewDisplayLimit) return body;
  final preview = body.characters.take(markdownPreviewDisplayLimit).toString();
  return '$preview\n\n---\n\n预览已截断以保持编辑流畅，保存、复制和分享仍使用完整 Markdown。';
}

int countTextMatches(String text, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return 0;
  final haystack = text.toLowerCase();
  var count = 0;
  var index = 0;
  while (true) {
    index = haystack.indexOf(needle, index);
    if (index < 0) return count;
    count += 1;
    index += needle.length;
  }
}

String markdownBlocksMatchingQuery(String markdown, String query) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return markdown;
  final blocks = markdown
      .split(RegExp(r'\n{2,}'))
      .map((block) => block.trim())
      .where((block) => block.isNotEmpty)
      .where((block) => block.toLowerCase().contains(needle))
      .toList();
  if (blocks.isEmpty) return '没有找到匹配内容。';
  return blocks.join('\n\n---\n\n');
}

String appFlowyMarkdownImportBody(String markdownBody) {
  return markdownBody.replaceAllMapped(
    RegExp(r'^(\s*)[-*]\s+\[([ xX])\]\s+(.*)$', multiLine: true),
    (match) {
      final indent = match.group(1) ?? '';
      final checked = match.group(2) ?? ' ';
      final text = match.group(3) ?? '';
      return '$indent- \\[$checked\\] $text';
    },
  );
}

String updateMarkdownAiMetadata({
  required String markdown,
  String title = '',
  required String summary,
  String category = '',
  required List<String> tags,
}) {
  final cleanSummary = summary.trim().isEmpty
      ? _summarize(markdown)
      : summary.trim();
  final cleanTitle = title.trim();
  final cleanCategory = category.trim();
  final cleanTags = tags
      .map((tag) => tag.trim())
      .where((tag) => tag.isNotEmpty)
      .toSet()
      .take(8)
      .toList();
  final frontmatterMatch = RegExp(
    r'^---\s*\n([\s\S]*?)\n---\s*\n?',
  ).firstMatch(markdown);
  final titleLine = cleanTitle.isEmpty
      ? null
      : 'title: ${_yamlInlineString(cleanTitle)}';
  final categoryLine = cleanCategory.isEmpty
      ? null
      : 'category: ${_yamlInlineString(cleanCategory)}';
  final tagsLine = 'tags: [${cleanTags.map(_yamlInlineString).join(', ')}]';
  final summaryLine = 'summary: ${_yamlInlineString(cleanSummary)}';
  late final String body;
  late final String frontmatter;

  if (frontmatterMatch == null) {
    frontmatter = [?titleLine, ?categoryLine, summaryLine, tagsLine].join('\n');
    body = markdown.trimLeft();
  } else {
    var current = frontmatterMatch.group(1) ?? '';
    if (titleLine != null) {
      current = _replaceOrAppendYamlLine(current, 'title', titleLine);
    }
    if (categoryLine != null) {
      current = _replaceOrAppendYamlLine(current, 'category', categoryLine);
    }
    current = _replaceOrAppendYamlLine(current, 'summary', summaryLine);
    current = _replaceOrAppendYamlLine(current, 'tags', tagsLine);
    frontmatter = current.trim();
    body = markdown.substring(frontmatterMatch.end).trimLeft();
  }

  var updatedBody = _replaceOrInsertAiSummarySection(body, cleanSummary);
  if (cleanTitle.isNotEmpty) {
    updatedBody = replaceMarkdownHeadingTitle(updatedBody, cleanTitle);
  }
  return '---\n$frontmatter\n---\n\n$updatedBody';
}

List<String> splitAiTags(String input) {
  return input
      .split(RegExp(r'[,，、\s]+'))
      .map((tag) => tag.trim())
      .where((tag) => tag.isNotEmpty)
      .toSet()
      .take(8)
      .toList();
}

String replaceMarkdownHeadingTitle(String markdown, String title) {
  final cleanTitle = title.trim();
  if (cleanTitle.isEmpty) return markdown;
  final pattern = RegExp(r'^#\s+.+$', multiLine: true);
  if (pattern.hasMatch(markdown)) {
    return markdown.replaceFirst(pattern, '# $cleanTitle');
  }
  final trimmed = markdown.trimLeft();
  if (trimmed.isEmpty) return '# $cleanTitle\n';
  return '# $cleanTitle\n\n$trimmed';
}

String _replaceOrAppendYamlLine(String yaml, String key, String replacement) {
  final pattern = RegExp('^$key:\\s*.*\$', multiLine: true);
  if (pattern.hasMatch(yaml)) return yaml.replaceFirst(pattern, replacement);
  return yaml.trimRight().isEmpty
      ? replacement
      : '${yaml.trimRight()}\n$replacement';
}

String _replaceOrInsertAiSummarySection(String markdown, String summary) {
  final pattern = RegExp(r'## AI 摘要\s+[\s\S]*?(?=\n## |\n# |\z)');
  if (pattern.hasMatch(markdown)) {
    return markdown.replaceFirst(pattern, '## AI 摘要\n\n$summary\n');
  }
  final trimmed = markdown.trimLeft();
  if (trimmed.isEmpty) return '## AI 摘要\n\n$summary\n';
  return '## AI 摘要\n\n$summary\n\n$trimmed';
}

ApiWorkflowDraft inferApiWorkflowDraft({
  required String name,
  required String endpoint,
  required String source,
}) {
  final jsonObject = _tryDecodeJsonObject(source);
  final fields = jsonObject == null
      ? _inferFieldsFromText(source)
      : inferApiFieldMappings(jsonObject);
  final successRule = jsonObject == null
      ? _inferSuccessRuleFromText(source)
      : _inferSuccessRule(jsonObject);
  final inputKinds = _inferInputKindsFromText(source);
  final headers = _inferHeaders(source);
  final bodyTemplate = _inferRequestBody(source);
  final draft = ApiWorkflowDraft(
    name: name,
    method: _inferHttpMethod(source),
    endpoint: endpoint.isNotEmpty ? endpoint : _inferEndpoint(source),
    successRule: successRule,
    headers: headers,
    bodyTemplate: bodyTemplate,
    timeoutSeconds: _inferTimeoutSeconds(source),
    retryCount: _inferRetryCount(source),
    inputKinds: inputKinds,
    primaryType: workflowCreatorTypeFromInputKinds(inputKinds),
    fields: fields,
    responseRoles: inferWorkflowResponseRoles(fields),
    enabled: false,
    testPassed: false,
    notes: jsonObject == null
        ? '基于文档文本做了弱推断；建议粘贴一段真实成功 JSON 后重新识别。'
        : '基于示例 JSON 自动识别；保存前请确认字段映射是否符合 API 实际返回。',
  );
  return ApiWorkflowDraft(
    name: draft.name,
    method: draft.method,
    endpoint: draft.endpoint,
    successRule: draft.successRule,
    headers: draft.headers,
    bodyTemplate: draft.bodyTemplate,
    timeoutSeconds: draft.timeoutSeconds,
    retryCount: draft.retryCount,
    inputKinds: draft.inputKinds,
    primaryType: draft.primaryType,
    fields: draft.fields,
    parameterRoles: inferWorkflowParameterRoles(draft),
    responseRoles: draft.responseRoles,
    enabled: draft.enabled,
    testPassed: draft.testPassed,
    notes: draft.notes,
  );
}

ApiWorkflowDraft mergeCurlIntoWorkflowDraft(
  ApiWorkflowDraft current,
  String curl,
) {
  final inferred = inferApiWorkflowDraft(
    name: current.name,
    endpoint: '',
    source: curl,
  );
  final endpoint = inferred.endpoint.trim().isEmpty
      ? current.endpoint
      : workflowEndpointWithoutQuery(inferred.endpoint);
  final queryParams = {
    ...current.queryParams,
    ...inferred.queryParams,
    ...workflowQueryParamsFromEndpoint(inferred.endpoint),
  };
  final merged = current.copyWith(
    method: inferred.method,
    endpoint: endpoint,
    headers: {...current.headers, ...inferred.headers},
    queryParams: queryParams,
    bodyTemplate: inferred.bodyTemplate.trim().isEmpty
        ? current.bodyTemplate
        : inferred.bodyTemplate,
    timeoutSeconds: inferred.timeoutSeconds,
    retryCount: inferred.retryCount,
    inputKinds: inferred.inputKinds,
    primaryType: inferred.primaryType,
    fields: {...inferred.fields, ...current.fields},
    responseRoles: {
      ...inferWorkflowResponseRoles({...inferred.fields, ...current.fields}),
      ...current.responseRoles,
    },
    testPassed: false,
    enabled: false,
  );
  return merged.copyWith(parameterRoles: inferWorkflowParameterRoles(merged));
}

Map<String, String> workflowQueryParamsFromEndpoint(String endpoint) {
  final uri = Uri.tryParse(endpoint.trim());
  if (uri == null || !uri.hasQuery) return const {};
  return uri.queryParameters.map(
    (key, value) => MapEntry(key.toString(), value.toString()),
  );
}

String workflowEndpointWithoutQuery(String endpoint) {
  final trimmed = endpoint.trim();
  final queryIndex = trimmed.indexOf('?');
  if (queryIndex < 0) return trimmed;
  return trimmed.substring(0, queryIndex);
}

Map<String, String> inferApiFieldMappings(Map<String, dynamic> data) {
  final flattened = <_JsonPathValue>[];
  _flattenJson(data, '', flattened);
  final result = <String, String>{};

  void pick(String target, List<String> names, {bool listPreferred = false}) {
    final candidates = flattened.where((item) {
      final key = item.path.split('.').last.toLowerCase();
      final path = item.path.toLowerCase();
      return names.any((name) => key == name || path.endsWith('.$name'));
    }).toList();
    if (candidates.isEmpty) return;
    candidates.sort((a, b) {
      final aList = a.path.contains('[]') ? 0 : 1;
      final bList = b.path.contains('[]') ? 0 : 1;
      if (listPreferred && aList != bList) return aList.compareTo(bList);
      return a.path.length.compareTo(b.path.length);
    });
    result[target] = candidates.first.path;
  }

  pick('title', const ['title', 'name', 'note_title', 'display_title']);
  pick('content', const [
    'content',
    'desc',
    'description',
    'text',
    'body',
    'article',
    'richtext',
  ]);
  pick('author', const [
    'author',
    'nickname',
    'user_name',
    'username',
    'creator',
    'owner',
  ]);
  pick('avatar', const ['avatar', 'avatar_url', 'headimgurl', 'profile_image']);
  pick('source_url', const ['url', 'source_url', 'link', 'share_url']);

  final imagePath = _firstUrlPath(flattened, const [
    'image',
    'images',
    'pic',
    'pics',
    'cover',
    'thumbnail',
    'urlDefault',
  ], RegExp(r'\.(png|jpe?g|webp|gif)(\?|$)', caseSensitive: false));
  if (imagePath != null) result['images'] = imagePath;

  final videoPath = _firstUrlPath(flattened, const [
    'video',
    'videos',
    'video_url',
    'masterUrl',
    'play_url',
  ], RegExp(r'\.(mp4|m3u8|mov)(\?|$)', caseSensitive: false));
  if (videoPath != null) result['video'] = videoPath;

  final audioPath = _firstUrlPath(flattened, const [
    'audio',
    'audios',
    'audio_url',
    'podcast',
    'mp3',
  ], RegExp(r'\.(mp3|m4a|aac|wav|flac)(\?|$)', caseSensitive: false));
  if (audioPath != null) result['audio'] = audioPath;

  return result;
}

Map<String, dynamic> mapWorkflowResponse(
  ApiWorkflowDraft draft,
  Map<String, dynamic> response,
) {
  String firstText(String role, List<String> fallbacks) {
    final path = workflowFieldPathForRole(draft, role, fallbacks);
    if (path == null || path.trim().isEmpty) return '';
    return _valuesAtJsonPath(response, path)
        .map((value) => value?.toString().trim() ?? '')
        .firstWhere((value) => value.isNotEmpty, orElse: () => '');
  }

  List<String> textList(String role, List<String> fallbacks) {
    final path = workflowFieldPathForRole(draft, role, fallbacks);
    if (path == null || path.trim().isEmpty) return const [];
    return _valuesAtJsonPath(response, path)
        .expand((value) => value is List ? value : [value])
        .map((value) => value?.toString().trim() ?? '')
        .where((value) => value.isNotEmpty)
        .toSet()
        .toList();
  }

  final images = textList('images', const ['images', 'image']);
  final videos = textList('videos', const ['videos', 'video']);
  final audios = textList('audios', const ['audios', 'audio']);
  final attachments = textList('attachments', const ['attachments', 'files']);
  final contentText = _markdownFromApiText(
    firstText('content', const ['content']),
  );
  final markdownText = _markdownFromApiText(
    firstText('markdown', const ['markdown']),
  );
  final transcriptText = _markdownFromApiText(
    firstText('transcript', const ['transcript']),
  );
  final platformText = firstText('platform', const ['platform']);
  final content = contentText.isNotEmpty
      ? contentText
      : (markdownText.isNotEmpty ? markdownText : transcriptText);
  final mapped = {
    'title': firstText('title', const ['title']),
    'content': content,
    'markdown': markdownText,
    'transcript': transcriptText,
    'summary': _markdownFromApiText(firstText('summary', const ['summary'])),
    'author': firstText('author', const ['author']),
    'author_avatar': firstText('author_avatar', const ['author_avatar']),
    'source_url': firstText('source_url', const ['source_url', 'url']),
    'published_at': firstText('published_at', const ['published_at']),
    'tags': textList('tags', const ['tags']),
    'tables': textList('tables', const ['tables']),
    'images': images,
    'videos': videos,
    'audios': audios,
    'attachments': {...attachments, ...images, ...videos, ...audios}.toList(),
    'platform': platformText.isEmpty ? 'workflow:${draft.name}' : platformText,
  };
  final templatedContent = workflowMarkdownBodyFromMapped(draft, mapped);
  if (templatedContent.trim().isNotEmpty) {
    mapped['content'] = templatedContent;
  }
  return mapped;
}

String workflowMarkdownBodyFromMapped(
  ApiWorkflowDraft draft,
  Map<String, dynamic> mapped,
) {
  final fields = parseWorkflowBodyTemplateFields(draft.notes);
  if (fields.isEmpty) return '';
  final renderModes = parseWorkflowBodyTemplateRenderModes(draft.notes);
  final blocks = <String>[];
  List<String> listValue(String key) {
    final value = mapped[key];
    if (value is List) {
      return value
          .map((item) => item.toString().trim())
          .where((item) => item.isNotEmpty)
          .toList();
    }
    if (value is String && value.trim().isNotEmpty) {
      return value
          .split(RegExp(r'[,，\n]'))
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList();
    }
    return const [];
  }

  String renderModeFor(String field) =>
      renderModes[field] ?? defaultWorkflowRenderMode(field);

  String linkList(String label, List<String> urls) =>
      urls.map((url) => '- [$label]($url)').join('\n');

  final attachments = listValue('attachments');
  for (final field in fields) {
    final rawValue = mapped[field]?.toString().trim() ?? '';
    final value = switch (field) {
      'content' ||
      'markdown' ||
      'transcript' ||
      'summary' => _markdownFromApiText(rawValue),
      _ => rawValue,
    };
    final renderMode = renderModeFor(field);
    switch (field) {
      case 'title':
        if ((mapped['title']?.toString().trim() ?? '').isNotEmpty) {
          blocks.add('# ${mapped['title']}');
        }
      case 'author':
        if ((mapped['author']?.toString().trim() ?? '').isNotEmpty) {
          blocks.add('作者：${mapped['author']}');
        }
      case 'source_url':
        if ((mapped['source_url']?.toString().trim() ?? '').isNotEmpty) {
          blocks.add('[原文链接](${mapped['source_url']})');
        }
      case 'content':
      case 'markdown':
      case 'transcript':
      case 'summary':
        if (value.isNotEmpty) {
          blocks.add(renderMode == 'ocr' ? '### OCR 文字\n\n$value' : value);
        }
      case 'images':
        final images = listValue('images').isNotEmpty
            ? listValue('images')
            : attachments.where(_isImageAttachment).toList();
        if (images.isNotEmpty) {
          blocks.add(
            renderMode == 'links'
                ? linkList('图片', images)
                : images.map((url) => '![]($url)').join('\n'),
          );
        }
      case 'videos':
        final videos = listValue('videos').isNotEmpty
            ? listValue('videos')
            : attachments
                  .where(
                    (url) => RegExp(
                      r'\.(mp4|m3u8|mov)(\?|$)',
                      caseSensitive: false,
                    ).hasMatch(url),
                  )
                  .toList();
        if (videos.isNotEmpty) {
          blocks.add(linkList('视频', videos));
        }
      case 'audios':
        final audios = listValue('audios').isNotEmpty
            ? listValue('audios')
            : attachments
                  .where(
                    (url) => RegExp(
                      r'\.(mp3|m4a|aac|wav|flac)(\?|$)',
                      caseSensitive: false,
                    ).hasMatch(url),
                  )
                  .toList();
        if (audios.isNotEmpty) {
          blocks.add(linkList('音频', audios));
        }
      case 'attachments':
        if (attachments.isNotEmpty) {
          blocks.add(
            attachments
                .map((url) => '- [${p.basename(Uri.decodeFull(url))}]($url)')
                .join('\n'),
          );
        }
      case 'tags':
        final tags = listValue('tags');
        if (tags.isNotEmpty) {
          blocks.add(tags.map((tag) => '#$tag').join(' '));
        }
      case 'published_at':
        if (value.isNotEmpty) blocks.add('发布时间：$value');
      case 'platform':
        if (value.isNotEmpty) blocks.add('平台：${platformDisplayName(value)}');
      default:
        if (value.isNotEmpty) blocks.add(value);
    }
  }
  return blocks.where((block) => block.trim().isNotEmpty).join('\n\n');
}

String? workflowFieldPathForRole(
  ApiWorkflowDraft draft,
  String role,
  List<String> fallbacks,
) {
  for (final entry in draft.responseRoles.entries) {
    if (entry.value == role) {
      final path = draft.fields[entry.key];
      if (path != null && path.trim().isNotEmpty) return path;
    }
  }
  for (final key in [role, ...fallbacks]) {
    final path = draft.fields[key];
    if (path != null && path.trim().isNotEmpty) return path;
  }
  return null;
}

Map<String, String> workflowMappedPreview(Map<String, dynamic> mapped) {
  final result = <String, String>{};
  for (final key in ['title', 'content', 'author', 'source_url']) {
    final value = mapped[key]?.toString().trim();
    if (value != null && value.isNotEmpty) {
      result[key] = value.length > 240
          ? '${value.substring(0, 240)}...'
          : value;
    }
  }
  final attachments = mapped['attachments'];
  if (attachments is List && attachments.isNotEmpty) {
    result['attachments'] = attachments.take(6).join('\n');
  }
  return result;
}

String workflowPreviewMarkdownFromMapped(Map<String, String> mapped) {
  final title = mapped['title']?.trim();
  final content = mapped['content']?.trim() ?? mapped['markdown']?.trim();
  final buffer = StringBuffer();
  if (title != null && title.isNotEmpty) {
    buffer.writeln('# $title');
    buffer.writeln();
  }
  if ((mapped['author'] ?? '').trim().isNotEmpty) {
    buffer.writeln('作者：${mapped['author']!.trim()}');
    buffer.writeln();
  }
  if ((mapped['source_url'] ?? '').trim().isNotEmpty) {
    final url = mapped['source_url']!.trim();
    buffer.writeln('[原文链接]($url)');
    buffer.writeln();
  }
  if (content != null && content.isNotEmpty) {
    buffer.writeln(content);
    buffer.writeln();
  }
  final attachments = mapped['attachments']?.trim();
  if (attachments != null && attachments.isNotEmpty) {
    buffer.writeln('## 附件');
    buffer.writeln();
    for (final item in attachments.split(RegExp(r'\r?\n'))) {
      final url = item.trim();
      if (url.isNotEmpty) buffer.writeln('- [$url]($url)');
    }
  }
  final markdown = buffer.toString().trim();
  return markdown.isEmpty ? '暂无可预览内容。' : markdown;
}

bool workflowResponseLooksSuccessful(
  ApiWorkflowDraft draft,
  Map<String, dynamic> response, {
  int? statusCode,
}) {
  final rule = draft.successRule.trim();
  if (rule.isEmpty) {
    final mapped = mapWorkflowResponse(draft, response);
    return (mapped['title']?.toString().trim().isNotEmpty ?? false) ||
        (mapped['content']?.toString().trim().isNotEmpty ?? false);
  }
  final clauses = rule
      .split(RegExp(r'\s+&&\s+', caseSensitive: false))
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty);
  return clauses.every(
    (clause) => _workflowSuccessRuleClauseMatches(
      draft,
      response,
      clause,
      statusCode: statusCode,
    ),
  );
}

bool apiTemplateResponseLooksSuccessful(
  ApiTemplate template,
  Map<String, dynamic> response, {
  int? statusCode,
}) {
  final draft = apiTemplateWorkflowDraft(template);
  return workflowResponseLooksSuccessful(
    draft,
    response,
    statusCode: statusCode,
  );
}

bool _workflowSuccessRuleClauseMatches(
  ApiWorkflowDraft draft,
  Map<String, dynamic> response,
  String clause, {
  int? statusCode,
}) {
  final lower = clause.toLowerCase();
  if (lower == 'http 2xx' || lower == 'http status 2xx') {
    return statusCode == null || (statusCode >= 200 && statusCode < 300);
  }
  if (lower.contains('title/content') && lower.contains('字段存在')) {
    final mapped = mapWorkflowResponse(draft, response);
    return (mapped['title']?.toString().trim().isNotEmpty ?? false) ||
        (mapped['content']?.toString().trim().isNotEmpty ?? false);
  }

  final existsCall = RegExp(
    r'^exists\((.+)\)$',
    caseSensitive: false,
  ).firstMatch(clause);
  if (existsCall != null) {
    return _successRulePathExists(response, existsCall.group(1)!.trim());
  }

  final existsSuffix = RegExp(
    r'^(.+?)\s+(?:exists|存在)$',
    caseSensitive: false,
  ).firstMatch(clause);
  if (existsSuffix != null) {
    return _successRulePathExists(response, existsSuffix.group(1)!.trim());
  }

  final notNull = RegExp(
    r'^(.+?)\s*!=\s*null$',
    caseSensitive: false,
  ).firstMatch(clause);
  if (notNull != null) {
    return _successRulePathExists(response, notNull.group(1)!.trim());
  }

  final equals = RegExp(r'^(.+?)\s*==\s*(.+)$').firstMatch(clause);
  if (equals == null) return true;
  final path = equals.group(1)!.trim();
  final expected = _normalizedSuccessRuleLiteral(equals.group(2)!.trim());
  final values = _successRuleValues(response, path, statusCode: statusCode);
  return values.any((value) => _successRuleValueEquals(value, expected));
}

List<Object?> _successRuleValues(
  Map<String, dynamic> response,
  String rawPath, {
  int? statusCode,
}) {
  final path = rawPath.trim();
  final normalized = path.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '.');
  if (const {
    'http.status',
    'http.status.code',
    'status.code',
    'status',
    'statuscode',
  }.contains(normalized)) {
    return statusCode == null ? const [] : [statusCode];
  }
  final direct = _valuesAtJsonPath(response, path);
  if (direct.isNotEmpty) return direct;
  for (final prefix in const ['response.', 'body.', 'json.']) {
    if (path.toLowerCase().startsWith(prefix)) {
      final alias = path.substring(prefix.length);
      final values = _valuesAtJsonPath(response, alias);
      if (values.isNotEmpty) return values;
    }
  }
  return const [];
}

bool _successRulePathExists(Map<String, dynamic> response, String path) {
  return _successRuleValues(response, path).any((value) {
    if (value == null) return false;
    if (value is String) return value.trim().isNotEmpty;
    if (value is Iterable) return value.isNotEmpty;
    if (value is Map) return value.isNotEmpty;
    return true;
  });
}

String _normalizedSuccessRuleLiteral(String raw) {
  final trimmed = raw.trim();
  if ((trimmed.startsWith('"') && trimmed.endsWith('"')) ||
      (trimmed.startsWith("'") && trimmed.endsWith("'"))) {
    return trimmed.substring(1, trimmed.length - 1);
  }
  return trimmed;
}

bool _successRuleValueEquals(Object? value, String expected) {
  if (value is bool) return value.toString() == expected.toLowerCase();
  if (value is num) return value.toString() == expected;
  return value?.toString().trim() == expected;
}

Map<String, String> _diagnosticMappedFields(Map<String, dynamic> mapped) {
  final result = <String, String>{};
  for (final key in ['title', 'content', 'author', 'platform']) {
    final value = mapped[key]?.toString().trim();
    if (value != null && value.isNotEmpty) {
      result[key] = value.length > 80 ? '${value.substring(0, 80)}...' : value;
    }
  }
  final attachments = mapped['attachments'];
  if (attachments is List && attachments.isNotEmpty) {
    result['attachments'] = '${attachments.length} 个';
  }
  return result;
}

String buildWorkflowDebugPrompt(List<WorkflowRunDiagnostic> diagnostics) {
  final encoder = const JsonEncoder.withIndent('  ');
  final payload = diagnostics.take(5).map((item) => item.toJson()).toList();
  return '''
请分析以下 mdAll API 工作流诊断日志，指出最可能的错误原因和下一步修复动作。

诊断日志：
${encoder.convert(payload)}
''';
}

String buildWorkflowDraftAiPrompt({
  required String source,
  required ApiWorkflowDraft localDraft,
}) {
  final encoder = const JsonEncoder.withIndent('  ');
  final sourcePreview = source.length > 10000
      ? '${source.substring(0, 10000)}\n\n[内容过长，已截断]'
      : source;
  return '''
请根据 API 文档、curl、Swagger 片段或示例 JSON，修正并补全 mdAll 工作流配置。

要求：
- 只输出一个 JSON 对象，不要代码块，不要解释。
- 顶层必须是 mdAll 工作流对象；不要输出 steps、nodes、edges、OpenAPI paths、n8n workflow 或其他包装结构。
- 顶层字段必须尽量使用：name、primary_type、method、endpoint、success_rule、headers、query_params、body_template、timeout_seconds、retry_count、input_kinds、fields、parameter_roles、parameter_options、response_roles、body_template_blocks、notes、enabled、test_passed。
- method 只能是 GET/POST/PUT/PATCH/DELETE。
- primary_type 只能是 link_capture/image_to_text/media_to_text/pdf_to_markdown/word_to_markdown/excel_to_markdown。
- input_kinds 只能从 link, image, audio, video, pdf, document, spreadsheet, file 中选择。
- 请求模板可使用 {url}, {url_encoded}, {url_apihz}, {attachment_url}, {file_url}, {media_url}, {image_url}, {audio_url}, {video_url}, {transcription_source_url}, {file_name}, {file_path}, {input_kind}。
- 如果 API 是 OpenAI-compatible 多模态图片识别，body_template 必须是 JSON 字符串，形如 {"model":"模型名","messages":[{"role":"user","content":[{"type":"text","text":"请识别图片文字，只输出文字。"},{"type":"image_url","image_url":{"url":"{image_url}"}}]}]}。
- fields 是返回 JSON 的字段路径，列表字段用 []，例如 data.images[].url。
- OpenAI-compatible chat completions 的正文返回路径应写为 choices[].message.content。
- parameter_roles 必须给每个 Header/Query/Body 参数标注含义：credential、input_object、fixed_value、runtime_choice、system_generated。
- runtime_choice 不允许默认值；若有选项，只写入 parameter_options，由用户调用时选择。
- response_roles 必须给每个返回字段标注语义：title、author、author_avatar、source_url、content、markdown、images、videos、audios、attachments、transcript、tables、summary、tags、published_at、platform。
- body_template_fields 或 body_template_blocks 必须给出推荐正文模板顺序，字段从 title, author, source_url, summary, content, markdown, transcript, images, videos, audios, attachments, tables, tags, published_at, platform 中选择。
- 如果使用 body_template_blocks，每个块应包含 field 和 render_mode；render_mode 从 paragraph、markdown、gallery、links、attachment_list、table、transcript、ocr 中选择。
- 正文模板要按工作流类型推荐：图文类优先正文和图片 Gallery，转写类优先 transcript，OCR 类优先图片和 OCR 文本，文档类优先 markdown/content 和表格。
- 未真实测试通过的工作流必须 enabled=false 且 test_passed=false。

本地初稿：
${encoder.convert(localDraft.toJson())}

用户提供的文档或示例：
$sourcePreview
''';
}

enum AiWorkflowResponseFormatMode { jsonSchema, jsonObject, plainText }

Map<String, dynamic> buildWorkflowDraftAiRequestBody({
  required String model,
  required String userPrompt,
  required AiWorkflowResponseFormatMode responseFormatMode,
}) {
  final body = <String, dynamic>{
    'model': model,
    'messages': [
      {
        'role': 'system',
        'content':
            '你是 mdAll 的 API 工作流配置助手。根据用户提供的 API 文档生成可执行工作流配置。只能返回 mdAll 工作流 JSON，禁止返回 steps/nodes/edges/n8n/OpenAPI 包装结构。即使请求已声明结构化输出，也必须遵守 schema 和字段枚举；未真实测试时 enabled=false,test_passed=false。',
      },
      {'role': 'user', 'content': userPrompt},
    ],
    'temperature': 0.1,
  };
  final responseFormat = workflowDraftAiResponseFormat(responseFormatMode);
  if (responseFormat != null) {
    body['response_format'] = responseFormat;
  }
  return body;
}

Map<String, dynamic>? workflowDraftAiResponseFormat(
  AiWorkflowResponseFormatMode mode,
) {
  return switch (mode) {
    AiWorkflowResponseFormatMode.jsonSchema => {
      'type': 'json_schema',
      'json_schema': {
        'name': 'mdall_api_workflow',
        'strict': true,
        'schema': workflowDraftJsonSchema(),
      },
    },
    AiWorkflowResponseFormatMode.jsonObject => {'type': 'json_object'},
    AiWorkflowResponseFormatMode.plainText => null,
  };
}

Map<String, dynamic> workflowDraftJsonSchema() {
  const workflowTypes = [
    'link_capture',
    'image_to_text',
    'media_to_text',
    'pdf_to_markdown',
    'word_to_markdown',
    'excel_to_markdown',
  ];
  const inputKinds = [
    'link',
    'image',
    'audio',
    'video',
    'pdf',
    'document',
    'spreadsheet',
    'file',
  ];
  const parameterRoles = [
    'credential',
    'input_object',
    'fixed_value',
    'runtime_choice',
    'system_generated',
  ];
  const responseRoles = [
    'title',
    'author',
    'author_avatar',
    'source_url',
    'content',
    'markdown',
    'images',
    'videos',
    'audios',
    'attachments',
    'transcript',
    'tables',
    'summary',
    'tags',
    'published_at',
    'platform',
  ];
  const bodyTemplateFields = [
    'title',
    'author',
    'source_url',
    'summary',
    'content',
    'markdown',
    'transcript',
    'images',
    'videos',
    'audios',
    'attachments',
    'tables',
    'tags',
    'published_at',
    'platform',
  ];
  const renderModes = [
    'paragraph',
    'markdown',
    'gallery',
    'links',
    'attachment_list',
    'table',
    'transcript',
    'ocr',
  ];
  final stringMap = {
    'type': 'object',
    'additionalProperties': {'type': 'string'},
  };
  return {
    'type': 'object',
    'additionalProperties': false,
    'required': [
      'name',
      'primary_type',
      'method',
      'endpoint',
      'success_rule',
      'headers',
      'query_params',
      'body_template',
      'timeout_seconds',
      'retry_count',
      'input_kinds',
      'fields',
      'parameter_roles',
      'parameter_options',
      'response_roles',
      'body_template_blocks',
      'notes',
      'enabled',
      'test_passed',
    ],
    'properties': {
      'name': {'type': 'string'},
      'primary_type': {'type': 'string', 'enum': workflowTypes},
      'method': {
        'type': 'string',
        'enum': ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'],
      },
      'endpoint': {'type': 'string'},
      'success_rule': {'type': 'string'},
      'headers': stringMap,
      'query_params': stringMap,
      'body_template': {'type': 'string'},
      'timeout_seconds': {'type': 'integer', 'minimum': 3, 'maximum': 120},
      'retry_count': {'type': 'integer', 'minimum': 0, 'maximum': 5},
      'input_kinds': {
        'type': 'array',
        'items': {'type': 'string', 'enum': inputKinds},
      },
      'fields': stringMap,
      'parameter_roles': {
        'type': 'object',
        'additionalProperties': {'type': 'string', 'enum': parameterRoles},
      },
      'parameter_options': {
        'type': 'object',
        'additionalProperties': {
          'type': 'array',
          'items': {'type': 'string'},
        },
      },
      'response_roles': {
        'type': 'object',
        'additionalProperties': {'type': 'string', 'enum': responseRoles},
      },
      'body_template_blocks': {
        'type': 'array',
        'items': {
          'type': 'object',
          'additionalProperties': false,
          'required': ['field', 'render_mode'],
          'properties': {
            'field': {'type': 'string', 'enum': bodyTemplateFields},
            'render_mode': {'type': 'string', 'enum': renderModes},
          },
        },
      },
      'notes': {'type': 'string'},
      'enabled': {'type': 'boolean'},
      'test_passed': {'type': 'boolean'},
    },
  };
}

String? chatCompletionMessageContent(Map<String, dynamic> decoded) {
  final choices = decoded['choices'];
  if (choices is! List || choices.isEmpty) return null;
  final first = choices.first;
  if (first is! Map || first['message'] is! Map) return null;
  return (first['message'] as Map)['content']?.toString();
}

ApiWorkflowDraft parseAiWorkflowDraft({
  required String content,
  required ApiWorkflowDraft fallback,
}) {
  final jsonText =
      RegExp(r'\{[\s\S]*\}').firstMatch(content)?.group(0) ?? content;
  final decoded = jsonDecode(jsonText);
  if (decoded is! Map) return fallback;
  final root = decoded['workflow'] is Map
      ? decoded['workflow'] as Map
      : decoded;
  final coercedRoot = coerceAiWorkflowRoot(root, fallback);
  final merged = <String, dynamic>{
    ...fallback.toJson(),
    ...coercedRoot,
  };
  final fields = coercedRoot['fields'];
  if (fields is Map && fields.isNotEmpty) {
    merged['fields'] = fields;
  } else {
    final coercedFields = coerceWorkflowFields(fields);
    if (coercedFields.isNotEmpty) {
      merged['fields'] = coercedFields;
    }
  }
  final headers = coercedRoot['headers'];
  if (headers is Map) merged['headers'] = headers;
  final query = coercedRoot['query_params'] ?? coercedRoot['query'];
  if (query is Map) merged['query_params'] = query;
  final templateFields = coerceWorkflowBodyTemplateFields(
    coercedRoot['body_template_fields'] ?? coercedRoot['body_template_blocks'],
  );
  if (templateFields.isNotEmpty) {
    merged['notes'] = upsertWorkflowBodyTemplateNotes(
      notes: merged['notes']?.toString() ?? fallback.notes,
      fields: templateFields,
      source: 'ai',
      renderModes: coerceWorkflowBodyTemplateRenderModes(
        coercedRoot['body_template_blocks'],
      ),
    );
  }
  var draft = ApiWorkflowDraft.fromJson(merged).copyWith(
    name: (merged['name']?.toString().trim().isNotEmpty ?? false)
        ? merged['name'].toString().trim()
        : fallback.name,
    endpoint: (merged['endpoint']?.toString().trim().isNotEmpty ?? false)
        ? merged['endpoint'].toString().trim()
        : fallback.endpoint,
  );
  if (draft.parameterRoles.isEmpty) {
    draft = draft.copyWith(parameterRoles: inferWorkflowParameterRoles(draft));
  }
  if (draft.responseRoles.isEmpty) {
    draft = draft.copyWith(
      responseRoles: inferWorkflowResponseRoles(draft.fields),
    );
  }
  if (parseWorkflowBodyTemplateFields(draft.notes).isEmpty) {
    final fields = defaultWorkflowBodyTemplateFieldsForDraft(draft);
    if (fields.isNotEmpty) {
      draft = draft.copyWith(
        notes: upsertWorkflowBodyTemplateNotes(
          notes: draft.notes,
          fields: fields,
          source: 'local',
          renderModes: defaultWorkflowBodyTemplateRenderModesForDraft(draft),
        ),
      );
    }
  }
  return draft;
}

Map<String, dynamic> coerceAiWorkflowRoot(
  Map<dynamic, dynamic> root,
  ApiWorkflowDraft fallback,
) {
  final normalized = root.map((key, value) => MapEntry(key.toString(), value));
  Map<String, dynamic> coerced = const {};
  if (normalized['nodes'] is List) {
    coerced = coerceWorkflowFromNodes(normalized);
  } else if (normalized['steps'] is List) {
    coerced = coerceWorkflowFromSteps(normalized);
  } else {
    coerced = coerceWorkflowFromGenericObject(normalized);
  }
  final merged = <String, dynamic>{...normalized, ...coerced};
  final endpoint = merged['endpoint'] ?? merged['url'];
  if (endpoint != null) merged['endpoint'] = endpoint.toString();
  final method = merged['method'];
  if (method == null || method.toString().trim().isEmpty) {
    merged['method'] = (merged['body_template'] ?? merged['body']) == null
        ? fallback.method
        : 'POST';
  }
  merged['headers'] = normalizeWorkflowStringMap(
    merged['headers'] ?? merged['headerParameters'],
  );
  merged['query_params'] = normalizeWorkflowStringMap(
    merged['query_params'] ?? merged['query'] ?? merged['queryParameters'],
  );
  final bodyTemplate =
      merged['body_template'] ??
      merged['body'] ??
      merged['bodyParameters'] ??
      merged['input'];
  if (bodyTemplate != null) {
    merged['body_template'] = workflowJsonTemplateText(bodyTemplate);
  }
  final fields = Map<String, String>.from(coerceWorkflowFields(merged['fields']));
  final responseRolesFromAi = <String, String>{};
  final rawResponseRoles = normalizeWorkflowStringMap(merged['response_roles']);
  for (final entry in rawResponseRoles.entries) {
    final key = normalizeWorkflowFieldName(entry.key);
    final value = entry.value.trim();
    if (workflowResponseRoleLabels.containsKey(value)) {
      if (key.isNotEmpty) responseRolesFromAi[key] = value;
      continue;
    }
    final path = normalizeWorkflowOutputPath(value);
    if (path.isEmpty || key.isEmpty) continue;
    fields[key] = path;
    responseRolesFromAi[key] = inferWorkflowResponseRole(key);
  }
  if (fields.isNotEmpty) {
    merged['fields'] = fields.map(
      (key, value) => MapEntry(key, normalizeWorkflowOutputPath(value)),
    );
  }
  final inputKinds = parseWorkflowInputKinds(
    merged['input_kinds'] ?? workflowInputKindsFromWorkflowMap(merged),
  );
  merged['input_kinds'] = inputKinds.toList()..sort();
  merged['primary_type'] =
      merged['primary_type']?.toString().trim().isNotEmpty == true
      ? merged['primary_type']
      : workflowCreatorTypeFromInputKinds(inputKinds);
  merged['parameter_roles'] = normalizeWorkflowStringMap(
    merged['parameter_roles'],
  );
  merged['response_roles'] = responseRolesFromAi.isNotEmpty
      ? responseRolesFromAi
      : rawResponseRoles;
  merged['parameter_options'] = normalizeWorkflowStringListMap(
    merged['parameter_options'],
  );
  merged['enabled'] = merged['enabled'] == true ? true : false;
  merged['test_passed'] = merged['test_passed'] == true;
  return merged;
}

Map<String, dynamic> coerceWorkflowFromSteps(Map<String, dynamic> root) {
  final steps = root['steps'];
  if (steps is! List) return const {};
  final step = steps.whereType<Map>().firstWhere(
    (item) =>
        item['endpoint'] != null ||
        item['url'] != null ||
        (item['data'] is Map && ((item['data'] as Map)['url'] != null)),
    orElse: () => const {},
  );
  if (step.isEmpty) return const {};
  final data = step['data'] is Map ? step['data'] as Map : const {};
  final output = step['output'] is Map ? step['output'] as Map : const {};
  final fields = <String, String>{};
  for (final entry in output.entries) {
    final key = normalizeWorkflowFieldName(entry.key.toString());
    final path = normalizeWorkflowOutputPath(entry.value.toString());
    if (key.isNotEmpty && path.isNotEmpty) fields[key] = path;
  }
  fields.putIfAbsent('content', () => 'choices[].message.content');
  final body =
      step['input'] ?? data['bodyParameters'] ?? data['body'] ?? data['json'];
  return {
    'name': root['name'] ?? step['name'] ?? '图片转文字工作流',
    'method': step['method'] ?? data['method'] ?? 'POST',
    'endpoint': step['endpoint'] ?? step['url'] ?? data['url'],
    'headers': step['headers'] ?? data['headers'] ?? data['headerParameters'],
    'body_template': body,
    'fields': fields,
    'success_rule': root['success_rule'] ?? 'HTTP 2xx && title/content 字段存在',
    'body_template_blocks': [
      {'field': 'content', 'render_mode': 'ocr'},
    ],
  };
}

Map<String, dynamic> coerceWorkflowFromNodes(Map<String, dynamic> root) {
  final nodes = root['nodes'];
  if (nodes is! List) return const {};
  final httpNode = nodes.whereType<Map>().firstWhere(
    (node) {
      final type = node['type']?.toString().toLowerCase() ?? '';
      final id = node['id']?.toString().toLowerCase() ?? '';
      final data = node['data'];
      return type.contains('http') ||
          id.contains('http') ||
          (data is Map && data['url'] != null);
    },
    orElse: () => const {},
  );
  if (httpNode.isEmpty) return const {};
  final data = httpNode['data'] is Map ? httpNode['data'] as Map : httpNode;
  final outputNode = nodes.whereType<Map>().firstWhere(
    (node) {
      final type = node['type']?.toString().toLowerCase() ?? '';
      final id = node['id']?.toString().toLowerCase() ?? '';
      return type.contains('output') || id.contains('output');
    },
    orElse: () => const {},
  );
  final outputData = outputNode['data'] is Map
      ? outputNode['data'] as Map
      : outputNode;
  final expression =
      outputData['expression'] ??
      outputData['path'] ??
      outputData['value'] ??
      'choices[].message.content';
  final body =
      data['bodyParameters'] ??
      data['body'] ??
      data['jsonBody'] ??
      data['body_template'];
  return {
    'name': root['name'] ?? data['name'] ?? '图片转文字工作流',
    'method': data['method'] ?? 'POST',
    'endpoint': data['url'] ?? data['endpoint'],
    'headers': data['headerParameters'] ?? data['headers'],
    'query_params': data['queryParameters'] ?? data['query'],
    'body_template': body,
    'fields': {'content': normalizeWorkflowOutputPath(expression.toString())},
    'success_rule': root['success_rule'] ?? 'HTTP 2xx && title/content 字段存在',
    'body_template_blocks': [
      {'field': 'content', 'render_mode': 'ocr'},
    ],
  };
}

Map<String, dynamic> coerceWorkflowFromGenericObject(
  Map<String, dynamic> root,
) {
  final fields = Map<String, String>.from(coerceWorkflowFields(root['fields']));
  final response = root['response'];
  if (response is Map) {
    final path =
        response['path'] ??
        response['json_path'] ??
        response['jsonPath'] ??
        response['output'];
    if (path != null && path.toString().trim().isNotEmpty) {
      fields.putIfAbsent('content', () => normalizeWorkflowOutputPath(path));
    }
  }
  final outputs = root['outputs'];
  if (outputs is List) {
    for (final item in outputs.whereType<Map>()) {
      final name = normalizeWorkflowFieldName(
        (item['name'] ?? item['key'] ?? item['field'] ?? item['type'] ?? '')
            .toString(),
      );
      final path =
          item['path'] ??
          item['value'] ??
          item['json_path'] ??
          item['jsonPath'] ??
          item['source'];
      if (name.isNotEmpty && path != null) {
        fields[name] = normalizeWorkflowOutputPath(path.toString());
      }
    }
  }
  final result = <String, dynamic>{};
  if (fields.isNotEmpty) result['fields'] = fields;
  if (root['body'] != null && root['body_template'] == null) {
    result['body_template'] = root['body'];
  }
  if (fields.containsKey('content') && root['body_template_blocks'] == null) {
    result['body_template_blocks'] = [
      {'field': 'content', 'render_mode': 'ocr'},
    ];
  }
  return result;
}

Map<String, String> normalizeWorkflowStringMap(Object? value) {
  if (value is! Map) return const {};
  return value.map(
    (key, item) => MapEntry(
      key.toString(),
      normalizeWorkflowTemplatePlaceholders(item?.toString() ?? ''),
    ),
  );
}

Map<String, List<String>> normalizeWorkflowStringListMap(Object? value) {
  if (value is! Map) return const {};
  return {
    for (final entry in value.entries)
      entry.key.toString(): switch (entry.value) {
        List items => items.map((item) => item.toString()).toList(),
        String text => text
            .split(RegExp(r'[,，\n]'))
            .map((item) => item.trim())
            .where((item) => item.isNotEmpty)
            .toList(),
        _ => const <String>[],
      },
  };
}

String workflowJsonTemplateText(Object? value) {
  final normalized = normalizeWorkflowTemplateObject(value);
  if (normalized == null) return '';
  if (normalized is String) {
    final text = normalized.trim();
    if (text.isEmpty) return '';
    try {
      jsonDecode(text);
      return text;
    } catch (_) {
      return text;
    }
  }
  return jsonEncode(normalized);
}

Object? normalizeWorkflowTemplateObject(Object? value) {
  if (value is Map) {
    return {
      for (final entry in value.entries)
        entry.key.toString(): normalizeWorkflowTemplateObject(entry.value),
    };
  }
  if (value is List) {
    return value.map(normalizeWorkflowTemplateObject).toList();
  }
  if (value is String) return normalizeWorkflowTemplatePlaceholders(value);
  return value;
}

String normalizeWorkflowTemplatePlaceholders(String value) {
  var text = value.trim();
  text = text.replaceAllMapped(
    RegExp(r'\{\{\s*\$credentials\.([a-zA-Z0-9_]+)\s*\}\}'),
    (match) => '{${normalizeWorkflowPlaceholderName(match.group(1) ?? '')}}',
  );
  text = text.replaceAllMapped(
    RegExp(
      r'\{\{\s*\$(?:node\.[^.]+\.data|node\.[^.]+\.json|json|input|vars|variables)\.([a-zA-Z0-9_]+)\s*\}\}',
    ),
    (match) => '{${normalizeWorkflowPlaceholderName(match.group(1) ?? '')}}',
  );
  text = text.replaceAllMapped(
    RegExp(r'\{\{\s*([a-zA-Z0-9_.]+)\s*\}\}'),
    (match) {
      final raw = match.group(1) ?? '';
      final last = raw.split('.').last;
      return '{${normalizeWorkflowPlaceholderName(last)}}';
    },
  );
  return text;
}

String normalizeWorkflowPlaceholderName(String raw) {
  final text = raw.trim().toLowerCase();
  if (text == 'apikey' || text == 'api_key' || text == 'key') {
    return 'api_key';
  }
  if (text == 'image' || text == 'imageurl') return 'image_url';
  if (text == 'media' || text == 'mediaurl') return 'media_url';
  if (text == 'file' || text == 'fileurl') return 'file_url';
  return text.replaceAll(RegExp(r'[^a-z0-9_]+'), '_');
}

String normalizeWorkflowOutputPath(String value) {
  var text = value.trim();
  if (text.isEmpty) return '';
  text = text
      .replaceAll(RegExp(r'^\{\{\s*'), '')
      .replaceAll(RegExp(r'\s*\}\}$'), '')
      .trim();
  text = text
      .replaceAll(RegExp(r'^\$node\.[^.]+\.json\.'), '')
      .replaceAll(RegExp(r'^\$json\.'), '')
      .replaceAll(RegExp(r'^json\.'), '')
      .replaceAll(RegExp(r'^response\.'), '')
      .replaceAll(RegExp(r'^body\.'), '');
  text = text.replaceAllMapped(
    RegExp(r'\[(\d+)\]'),
    (_) => '[]',
  );
  text = text.replaceAll(RegExp(r'^\.+'), '');
  if (text.contains('{') || text.contains('}')) return '';
  return text;
}

Set<String> workflowInputKindsFromWorkflowMap(Map<String, dynamic> root) {
  final text = jsonEncode(root).toLowerCase();
  final kinds = <String>{};
  if (text.contains('image_url') ||
      text.contains('{image_url}') ||
      text.contains('图片') ||
      text.contains('ocr') ||
      text.contains('vision')) {
    kinds.add('image');
  }
  if (text.contains('audio_url') || text.contains('音频')) kinds.add('audio');
  if (text.contains('video_url') || text.contains('视频')) kinds.add('video');
  if (text.contains('pdf')) kinds.add('pdf');
  if (text.contains('docx') || text.contains('word')) kinds.add('document');
  if (text.contains('xlsx') || text.contains('excel')) kinds.add('spreadsheet');
  if (kinds.isEmpty) kinds.add('link');
  return kinds;
}

List<String> defaultWorkflowBodyTemplateFieldsForDraft(
  ApiWorkflowDraft draft,
) {
  final fields = draft.fields.keys.toSet();
  if (draft.primaryType == 'image_to_text') {
    return [
      if (fields.contains('images')) 'images',
      if (fields.contains('content')) 'content',
      if (fields.contains('markdown')) 'markdown',
    ];
  }
  if (draft.primaryType == 'media_to_text') {
    return [
      if (fields.contains('transcript')) 'transcript',
      if (fields.contains('content')) 'content',
      if (fields.contains('attachments')) 'attachments',
    ];
  }
  return [
    for (final field in const [
      'title',
      'author',
      'source_url',
      'summary',
      'content',
      'markdown',
      'images',
      'videos',
      'audios',
      'attachments',
      'tags',
    ])
      if (fields.contains(field)) field,
  ];
}

Map<String, String> defaultWorkflowBodyTemplateRenderModesForDraft(
  ApiWorkflowDraft draft,
) {
  if (draft.primaryType == 'image_to_text') {
    return const {'content': 'ocr', 'images': 'gallery'};
  }
  if (draft.primaryType == 'media_to_text') {
    return const {'transcript': 'transcript'};
  }
  return const {};
}

Map<String, String> coerceWorkflowFields(Object? fields) {
  if (fields is Map) {
    return fields.map(
      (key, value) => MapEntry(key.toString(), value.toString()),
    );
  }
  if (fields is! List) return const {};
  final result = <String, String>{};
  for (final item in fields) {
    if (item is! Map) continue;
    final name =
        item['name'] ??
        item['key'] ??
        item['field'] ??
        item['target'] ??
        item['type'];
    final path =
        item['path'] ??
        item['value'] ??
        item['json_path'] ??
        item['jsonPath'] ??
        item['source'];
    final normalizedName = normalizeWorkflowFieldName(name?.toString() ?? '');
    final normalizedPath = path?.toString().trim() ?? '';
    if (normalizedName.isNotEmpty && normalizedPath.isNotEmpty) {
      result[normalizedName] = normalizedPath;
    }
  }
  return result;
}

List<String> coerceWorkflowBodyTemplateFields(Object? value) {
  final allowed = workflowBodyTemplateDefaultFields.toSet()
    ..addAll(const ['author', 'source_url', 'published_at', 'platform']);
  Iterable<Object?> rawItems;
  if (value is String) {
    rawItems = value.split(RegExp(r'[,，\n]'));
  } else if (value is List) {
    rawItems = value;
  } else {
    return const [];
  }
  final result = <String>[];
  for (final item in rawItems) {
    final raw = item is Map
        ? (item['field'] ?? item['name'] ?? item['role'] ?? item['key'])
        : item;
    final field = normalizeWorkflowBodyTemplateField(raw?.toString() ?? '');
    if (field == null || field.isEmpty || !allowed.contains(field)) continue;
    if (!result.contains(field)) result.add(field);
  }
  return result;
}

Map<String, String> coerceWorkflowBodyTemplateRenderModes(Object? value) {
  final allowed = workflowBodyTemplateDefaultFields.toSet()
    ..addAll(const ['author', 'source_url', 'published_at', 'platform']);
  if (value is! List) return const {};
  final result = <String, String>{};
  for (final item in value) {
    if (item is! Map) continue;
    final rawField =
        item['field'] ?? item['name'] ?? item['role'] ?? item['key'];
    final field = normalizeWorkflowBodyTemplateField(
      rawField?.toString() ?? '',
    );
    if (field == null || field.isEmpty) continue;
    if (!allowed.contains(field)) continue;
    final rawMode =
        item['render'] ??
        item['render_mode'] ??
        item['mode'] ??
        item['display'] ??
        item['type'];
    final mode = normalizeWorkflowRenderMode(rawMode?.toString() ?? '');
    if (mode != 'auto') result[field] = mode;
  }
  return result;
}

String? normalizeWorkflowBodyTemplateField(String value) {
  final text = value.trim();
  if (text.isEmpty) return null;
  final normalized = normalizeWorkflowFieldName(text);
  return switch (normalized) {
    'image' => 'images',
    'video' => 'videos',
    'audio' => 'audios',
    'avatar' => 'author_avatar',
    _ => normalized,
  };
}

String normalizeWorkflowFieldName(String value) {
  final text = value.trim().toLowerCase();
  return switch (text) {
    '标题' || 'name' || 'title' => 'title',
    '正文' ||
    '内容' ||
    'content' ||
    'text' ||
    'transcript' ||
    'markdown' => 'content',
    '作者' || 'author' || 'user' || 'nickname' => 'author',
    '图片' || 'image' || 'images' || 'pics' => 'images',
    '视频' || 'video' || 'videos' => 'video',
    '音频' || 'audio' || 'audios' => 'audio',
    '链接' || '来源' || 'source' || 'source_url' || 'url' => 'source_url',
    '头像' || 'avatar' => 'avatar',
    _ => text,
  };
}

String localWorkflowDebugAdvice(List<WorkflowRunDiagnostic> diagnostics) {
  if (diagnostics.isEmpty) return '暂无诊断记录。先运行一次工作流测试或剪藏，再回来分析。';
  final item = diagnostics.first;
  final message = item.message.toLowerCase();
  final stage = item.stage;
  final suggestions = <String>[];
  if (stage.contains('配置检查')) {
    suggestions.add('检查 Endpoint 是否为空，且必须以 http:// 或 https:// 开头。');
  }
  if (stage.contains('HTTP 请求') || message.contains('socketexception')) {
    suggestions.add('确认 API 地址可访问，域名、端口、代理和网络权限是否正确。');
  }
  if (message.contains('connection refused')) {
    suggestions.add('目标服务拒绝连接，通常是端口不对、服务没启动，或模拟器/设备无法访问本机地址。');
  }
  if (stage.contains('JSON 解析')) {
    suggestions.add('API 返回的不是 JSON 对象，检查接口是否返回 HTML、纯文本、鉴权错误页或被重定向。');
  }
  if (stage.contains('成功规则')) {
    suggestions.add('成功规则没有命中，检查 code/success/errcode 字段路径和值是否和真实返回一致。');
  }
  if (stage.contains('字段映射')) {
    suggestions.add(
      '请求成功但字段没抽到，打开字段映射，把 title/content/images 等路径改成真实 JSON 路径。',
    );
  }
  if (suggestions.isEmpty) {
    suggestions.add('查看最近诊断里的阶段和消息，优先确认请求是否成功，再确认成功规则和字段路径。');
  }
  return suggestions.take(5).map((text) => '- $text').join('\n');
}

List<Object?> _valuesAtJsonPath(Object? data, String path) {
  final parts = path
      .split('.')
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();
  return _valuesAtJsonPathParts(data, parts);
}

List<Object?> _valuesAtJsonPathParts(Object? cursor, List<String> parts) {
  if (parts.isEmpty) return [cursor];
  if (cursor is List) {
    return [for (final item in cursor) ..._valuesAtJsonPathParts(item, parts)];
  }
  final part = parts.first;
  final wantsList = part.endsWith('[]');
  final key = wantsList ? part.substring(0, part.length - 2) : part;
  if (cursor is! Map || !cursor.containsKey(key)) return const [];
  final value = cursor[key];
  final rest = parts.sublist(1);
  if (wantsList) {
    if (value is List) {
      return [for (final item in value) ..._valuesAtJsonPathParts(item, rest)];
    }
    return _valuesAtJsonPathParts(value, rest);
  }
  return _valuesAtJsonPathParts(value, rest);
}

String? _frontmatterValue(String markdown, String key) {
  final match = RegExp(
    '^$key:\\s*"?([^"\\n]+)"?',
    multiLine: true,
  ).firstMatch(markdown);
  return match?.group(1)?.trim();
}

String? _extractSection(String markdown, String heading) {
  final match = RegExp(
    '## $heading\\s+([\\s\\S]*?)(\\n## |\\n# |\\z)',
  ).firstMatch(markdown);
  return match?.group(1)?.trim();
}

List<String> _extractAttachments(String markdown) {
  final result = <String>{};
  result.addAll(frontmatterAttachments(markdown));
  for (final item in extractMarkdownLinkTargets(markdown)) {
    final trimmed = item.trim();
    if (trimmed.isNotEmpty) result.add(trimmed);
  }
  return result.toList();
}

List<String> frontmatterAttachments(String markdown) {
  final inline = RegExp(
    r'^attachments:\s*\[(.*?)\]',
    multiLine: true,
    dotAll: true,
  ).firstMatch(markdown)?.group(1);
  if (inline == null) return const [];
  return inline
      .split(',')
      .map((item) => item.replaceAll('"', '').replaceAll("'", '').trim())
      .where((item) => item.isNotEmpty)
      .toList();
}

List<String> extractMarkdownLinkTargets(String markdown) {
  final targets = <String>[];
  var index = 0;
  while (index < markdown.length) {
    final start = markdown.indexOf('](', index);
    if (start == -1) break;
    var cursor = start + 2;
    var depth = 1;
    while (cursor < markdown.length) {
      final char = markdown[cursor];
      if (char == '\n' || char == '\r') break;
      if (char == '(') {
        depth += 1;
      } else if (char == ')') {
        depth -= 1;
        if (depth == 0) {
          targets.add(markdown.substring(start + 2, cursor));
          cursor += 1;
          break;
        }
      }
      cursor += 1;
    }
    index = cursor;
  }
  return targets;
}

String _titleFromText(String input) {
  final link = firstUrlInText(input);
  final withoutLink = link == null ? input : input.replaceFirst(link, '');
  final trimmed = withoutLink.replaceAll('\n', ' ').trim();
  if (trimmed.startsWith('http')) return Uri.tryParse(trimmed)?.host ?? '网页剪藏';
  if (trimmed.isEmpty && link != null) {
    return Uri.tryParse(link)?.host ?? '网页剪藏';
  }
  return trimmed.length > 28 ? trimmed.substring(0, 28) : trimmed;
}

String _summarize(String content) {
  final plain = content.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (plain.isEmpty) return '内容已整理为 Markdown。';
  return plain.length > 96 ? '${plain.substring(0, 96)}...' : plain;
}

List<String> _autoTags(String input, String content) {
  final text = '$input $content';
  final platform = platformFromUrl(text);
  return [
    if (_platformTag(platform) != null) _platformTag(platform)!,
    if (text.contains('API')) 'API',
    if (text.contains('AI') || text.contains('智能')) 'AI',
    if (text.contains('PDF')) 'PDF',
    '剪藏',
  ];
}

String platformFromUrl(String input) {
  final text = input.toLowerCase();
  if (_looksLikeXhs(text)) return 'xiaohongshu';
  if (_looksLikeArticle(text)) return 'wechat_article';
  if (text.contains('zhihu.com') || text.contains('知乎')) return 'zhihu';
  if (text.contains('douyin.com') ||
      text.contains('iesdouyin.com') ||
      text.contains('抖音')) {
    return 'douyin';
  }
  if (text.contains('xiaoyuzhoufm.com') || text.contains('小宇宙')) {
    return 'xiaoyuzhou';
  }
  if (text.contains('bilibili.com') ||
      text.contains('b23.tv') ||
      text.contains('哔哩哔哩')) {
    return 'bilibili';
  }
  if (text.contains('weibo.com') || text.contains('微博')) return 'weibo';
  if (text.contains('douban.com') || text.contains('豆瓣')) return 'douban';
  if (text.contains('okjike.com') || text.contains('即刻')) return 'jike';
  return input.trim().startsWith(RegExp(r'https?://')) ? 'web' : 'manual';
}

String captureFolderForPlatform(String platform) {
  return switch (platform) {
    'xiaohongshu' => 'Clippings/Xiaohongshu',
    'wechat_article' => 'Clippings/WeChat',
    'zhihu' => 'Clippings/Zhihu',
    'douyin' => 'Clippings/Douyin',
    'xiaoyuzhou' => 'Clippings/Xiaoyuzhou',
    'bilibili' => 'Clippings/Bilibili',
    'weibo' => 'Clippings/Weibo',
    'douban' => 'Clippings/Douban',
    'jike' => 'Clippings/Jike',
    'web' || 'manual' => 'Inbox',
    _ => 'Clippings/Web',
  };
}

String platformDisplayName(String platform) {
  return _platformTag(platform) ??
      switch (platform) {
        'web' => '网页',
        'manual' => '文本',
        _ => '内容',
      };
}

String? _platformTag(String platform) {
  return switch (platform) {
    'xiaohongshu' => '小红书',
    'wechat_article' => '公众号',
    'zhihu' => '知乎',
    'douyin' => '抖音',
    'xiaoyuzhou' => '小宇宙',
    'bilibili' => 'Bilibili',
    'weibo' => '微博',
    'douban' => '豆瓣',
    'jike' => '即刻',
    _ => null,
  };
}

bool _looksLikeXhs(String input) =>
    input.contains('xiaohongshu.com') ||
    input.contains('xhslink.com') ||
    input.contains('小红书');

bool _looksLikeArticle(String input) =>
    input.contains('mp.weixin.qq.com') ||
    input.contains('baijiahao.baidu.com') ||
    input.contains('toutiao.com');

class _JsonPathValue {
  const _JsonPathValue(this.path, this.value);

  final String path;
  final Object? value;
}

Map<String, dynamic>? _tryDecodeJsonObject(String source) {
  final trimmed = source.trim();
  final candidates = <String>[
    trimmed,
    for (final block in RegExp(
      r'```(?:json)?\s*([\s\S]*?)```',
    ).allMatches(trimmed))
      block.group(1) ?? '',
  ];
  final firstBrace = trimmed.indexOf('{');
  final lastBrace = trimmed.lastIndexOf('}');
  if (firstBrace >= 0 && lastBrace > firstBrace) {
    candidates.add(trimmed.substring(firstBrace, lastBrace + 1));
  }

  for (final candidate in candidates.where((item) => item.trim().isNotEmpty)) {
    try {
      final decoded = jsonDecode(candidate);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) {
        return decoded.map((key, value) => MapEntry(key.toString(), value));
      }
    } catch (_) {
      continue;
    }
  }
  return null;
}

void _flattenJson(Object? value, String path, List<_JsonPathValue> output) {
  if (value is Map) {
    for (final entry in value.entries) {
      final key = entry.key.toString();
      final nextPath = path.isEmpty ? key : '$path.$key';
      _flattenJson(entry.value, nextPath, output);
    }
    return;
  }
  if (value is List) {
    output.add(_JsonPathValue(path, value));
    for (final item in value.take(3)) {
      _flattenJson(item, '$path[]', output);
    }
    return;
  }
  if (path.isNotEmpty) {
    output.add(_JsonPathValue(path, value));
  }
}

String? _firstUrlPath(
  List<_JsonPathValue> flattened,
  List<String> nameHints,
  RegExp extensionPattern,
) {
  final lowerHints = nameHints.map((hint) => hint.toLowerCase()).toList();
  final candidates = flattened.where((item) {
    final value = item.value;
    final text = value is String ? value : '';
    final path = item.path.toLowerCase();
    final hasNameHint = lowerHints.any(path.contains);
    final looksUrl = text.startsWith('http://') || text.startsWith('https://');
    return hasNameHint || (looksUrl && extensionPattern.hasMatch(text));
  }).toList();
  if (candidates.isEmpty) return null;
  candidates.sort((a, b) {
    final aList = a.path.contains('[]') ? 0 : 1;
    final bList = b.path.contains('[]') ? 0 : 1;
    if (aList != bList) return aList.compareTo(bList);
    return a.path.length.compareTo(b.path.length);
  });
  return candidates.first.path;
}

String _inferSuccessRule(Map<String, dynamic> data) {
  final flattened = <_JsonPathValue>[];
  _flattenJson(data, '', flattened);
  for (final item in flattened) {
    final key = item.path.split('.').last.toLowerCase();
    final value = item.value;
    if (['code', 'status', 'errcode'].contains(key) &&
        (value == 0 || value == 200 || value == '0' || value == '200')) {
      return '${item.path} == $value';
    }
    if (['success', 'ok'].contains(key) && value == true) {
      return '${item.path} == true';
    }
  }
  return 'HTTP 2xx && title/content 字段存在';
}

Map<String, String> _inferFieldsFromText(String source) {
  final result = <String, String>{};
  final rules = <String, List<String>>{
    'title': ['title', '标题', 'note_title'],
    'content': [
      'content',
      '正文',
      'desc',
      'description',
      'text',
      'transcript',
      'transcription',
      'markdown',
    ],
    'author': ['author', '作者', 'nickname', 'user'],
    'images': ['images', '图片', 'image_urls', 'pics'],
    'video': ['video', '视频', 'video_url'],
    'audio': ['audio', '音频', 'audio_url'],
  };
  final lower = source.toLowerCase();
  for (final entry in rules.entries) {
    final hit = entry.value.firstWhere(
      (item) => lower.contains(item.toLowerCase()),
      orElse: () => '',
    );
    if (hit.isNotEmpty) {
      result[entry.key] = hit;
    }
  }
  return result;
}

String _inferSuccessRuleFromText(String source) {
  final lower = source.toLowerCase();
  if (lower.contains('code') && lower.contains('200')) return 'code == 200';
  if (lower.contains('errcode') && lower.contains('0')) return 'errcode == 0';
  if (lower.contains('success')) return 'success == true';
  return 'HTTP 2xx && title/content 字段存在';
}

String _inferHttpMethod(String source) {
  final lower = source.toLowerCase();
  if (lower.contains('curl') && lower.contains('-x post')) return 'POST';
  if (lower.contains('curl') &&
      (lower.contains(' --data') || lower.contains(' -d '))) {
    return 'POST';
  }
  if (RegExp(
    r'\bpost\s+(?:/|https?://)',
    caseSensitive: false,
  ).hasMatch(source)) {
    return 'POST';
  }
  if (RegExp(
    r'\bput\s+(?:/|https?://)',
    caseSensitive: false,
  ).hasMatch(source)) {
    return 'PUT';
  }
  if (lower.contains('"post"') || lower.contains('method: post')) return 'POST';
  if (lower.contains('"put"') || lower.contains('method: put')) return 'PUT';
  return 'GET';
}

Set<String> _inferInputKindsFromText(String source) {
  final lower = source.toLowerCase();
  final kinds = <String>{};
  if (lower.contains('audio') ||
      lower.contains('speech') ||
      lower.contains('transcription') ||
      lower.contains('语音') ||
      lower.contains('音频') ||
      lower.contains('转写')) {
    kinds.add('audio');
  }
  if (lower.contains('image') ||
      lower.contains('ocr') ||
      lower.contains('vision') ||
      lower.contains('图片') ||
      lower.contains('图像')) {
    kinds.add('image');
  }
  if (lower.contains('video') || lower.contains('视频')) {
    kinds.add('video');
  }
  if (lower.contains('pdf')) {
    kinds.add('pdf');
  }
  if (lower.contains('docx') ||
      lower.contains('word') ||
      lower.contains('文档')) {
    kinds.add('document');
  }
  if (lower.contains('xlsx') ||
      lower.contains('excel') ||
      lower.contains('csv') ||
      lower.contains('表格')) {
    kinds.add('spreadsheet');
  }
  if (kinds.isEmpty) kinds.add('link');
  return kinds;
}

String _inferEndpoint(String source) {
  final match = RegExp(
    r'''https?://[^\s"'<>\\]+''',
    caseSensitive: false,
  ).firstMatch(source);
  return match?.group(0) ?? '';
}

int _inferTimeoutSeconds(String source) {
  final match = RegExp(
    r'(?:timeout|超时)[^\d]{0,12}(\d{1,3})',
    caseSensitive: false,
  ).firstMatch(source);
  return _intInRange(match?.group(1), fallback: 18, min: 3, max: 120);
}

int _inferRetryCount(String source) {
  final match = RegExp(
    r'(?:retry|retries|重试)[^\d]{0,12}(\d{1,2})',
    caseSensitive: false,
  ).firstMatch(source);
  return _intInRange(match?.group(1), fallback: 0, min: 0, max: 5);
}

Map<String, String> _inferHeaders(String source) {
  final headers = <String, String>{};
  for (final match in RegExp(
    r'''(?:-H|--header)\s+['"]([^'"]+)['"]''',
    caseSensitive: false,
  ).allMatches(source)) {
    headers.addAll(parseWorkflowHeaders(match.group(1) ?? ''));
  }
  return headers;
}

String _inferRequestBody(String source) {
  final match = RegExp(
    r'''(?:--data(?:-raw|-binary)?|-d)\s+(['"])([\s\S]*?)\1''',
    caseSensitive: false,
  ).firstMatch(source);
  return match?.group(2)?.trim() ?? '';
}

String? _valueAt(Map<String, dynamic> data, List<String> paths) {
  for (final path in paths) {
    Object? cursor = data;
    for (final part in path.split('.')) {
      if (cursor is Map && cursor.containsKey(part)) {
        cursor = cursor[part];
      } else {
        cursor = null;
        break;
      }
    }
    if (cursor != null) {
      final value = cursor.toString().trim();
      if (value.isNotEmpty) {
        return value.length > 220 ? '${value.substring(0, 220)}...' : value;
      }
    }
  }
  return null;
}

List<String> _extractImageUrls(Map<String, dynamic>? data) {
  if (data == null) return const [];
  final urls = <String>{};
  void collect(Object? value, {String key = ''}) {
    if (value is Map) {
      for (final entry in value.entries) {
        collect(entry.value, key: entry.key.toString().toLowerCase());
      }
      return;
    }
    if (value is List) {
      for (final item in value) {
        collect(item, key: key);
      }
      return;
    }
    if (value is! String) return;
    final text = value.trim();
    if (text.isEmpty) return;
    final keyLooksImage =
        key.contains('image') ||
        key.contains('pic') ||
        key.contains('cover') ||
        key.contains('thumb') ||
        key.contains('urlDefault'.toLowerCase());
    final valueLooksImage = RegExp(
      r'\.(png|jpe?g|webp|gif|bmp|heic|heif|avif)(\?|$)',
      caseSensitive: false,
    ).hasMatch(text);
    if ((keyLooksImage || valueLooksImage) &&
        (text.startsWith('http://') || text.startsWith('https://'))) {
      urls.add(text);
    }
  }

  collect(data);
  return urls.toList();
}

List<String> _extractVideoUrls(Map<String, dynamic>? data) {
  if (data == null) return const [];
  final urls = <String>{};
  void collect(Object? value, {String key = ''}) {
    if (value is Map) {
      for (final entry in value.entries) {
        collect(entry.value, key: entry.key.toString().toLowerCase());
      }
      return;
    }
    if (value is List) {
      for (final item in value) {
        collect(item, key: key);
      }
      return;
    }
    if (value is! String) return;
    final text = value.trim();
    if (text.isEmpty) return;
    final keyLooksVideo =
        key.contains('video') ||
        key.contains('play') ||
        key.contains('master') ||
        key.contains('backup') ||
        key.contains('m3u8');
    final valueLooksVideo = RegExp(
      r'\.(mp4|m3u8|mov|webm)(\?|$)',
      caseSensitive: false,
    ).hasMatch(text);
    if ((keyLooksVideo || valueLooksVideo) &&
        (text.startsWith('http://') || text.startsWith('https://'))) {
      urls.add(text);
    }
  }

  collect(data);
  return urls.toList();
}

Map<String, dynamic> mapApiTemplateResponse(
  ApiTemplate template,
  Map<String, dynamic> data, {
  String sourceUrl = '',
}) {
  String first(String key) {
    final value = firstTemplateFieldValue(data, template.fields[key]);
    return value?.toString().trim() ?? '';
  }

  List<String> list(String key) {
    return templateFieldValues(data, template.fields[key])
        .expand((value) => value is List ? value : [value])
        .map((value) => value?.toString().trim() ?? '')
        .where((value) => value.startsWith(RegExp(r'https?://')))
        .toSet()
        .toList();
  }

  final title = first('title');
  final content = first('content');
  final author = first('author');
  final source = first('source_url').isEmpty
      ? first('source')
      : first('source_url');
  final images = [
    ...list('images'),
    if (!template.fields.containsKey('images')) ..._extractImageUrls(data),
  ];
  final videos = [
    ...list('video'),
    if (!template.fields.containsKey('video')) ..._extractVideoUrls(data),
  ];
  final audios = [
    ...list('audio'),
    if (!template.fields.containsKey('audio')) ..._extractAudioUrls(data),
  ];
  return {
    if (title.isNotEmpty) 'title': title,
    if (content.isNotEmpty) 'content': content,
    if (content.isNotEmpty) 'desc': content,
    if (author.isNotEmpty) 'author': author,
    if (author.isNotEmpty) 'nickname': author,
    'source_url': source.isNotEmpty ? source : sourceUrl,
    'attachments': {...images, ...videos, ...audios}.toList(),
  };
}

Object? firstTemplateFieldValue(Map<String, dynamic> data, String? expression) {
  return templateFieldValues(data, expression).firstOrNull;
}

List<Object?> templateFieldValues(
  Map<String, dynamic> data,
  String? expression,
) {
  if (expression == null || expression.trim().isEmpty) return const [];
  for (final path in expression.split('|')) {
    final values = _valuesAtJsonPath(
      data,
      path.trim(),
    ).where((value) => value != null).toList();
    if (values.isNotEmpty) return values;
  }
  return const [];
}

List<String> _extractAudioUrls(Map<String, dynamic>? data) {
  if (data == null) return const [];
  final urls = <String>{};
  void collect(Object? value, {String key = ''}) {
    if (value is Map) {
      for (final entry in value.entries) {
        collect(entry.value, key: entry.key.toString().toLowerCase());
      }
      return;
    }
    if (value is List) {
      for (final item in value) {
        collect(item, key: key);
      }
      return;
    }
    if (value is! String) return;
    final text = value.trim();
    if (text.isEmpty) return;
    final keyLooksAudio =
        key.contains('audio') ||
        key.contains('music') ||
        key.contains('podcast') ||
        key.contains('mp3') ||
        key.contains('voice');
    final valueLooksAudio = RegExp(
      r'\.(mp3|m4a|aac|wav|flac|ogg|opus)(\?|$)',
      caseSensitive: false,
    ).hasMatch(text);
    if ((keyLooksAudio || valueLooksAudio) &&
        (text.startsWith('http://') || text.startsWith('https://'))) {
      urls.add(text);
    }
  }

  collect(data);
  return urls.toList();
}
