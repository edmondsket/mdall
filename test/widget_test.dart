import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:appflowy_editor/appflowy_editor.dart' as af;
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mdall_app/main.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:yaml/yaml.dart';

Future<void> _pumpInteractionFrames(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 180));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'buildMdAllMarkdown writes frontmatter, gallery, attachments and source',
    () {
      final markdown = buildMdAllMarkdown(
        title: '小红书测试笔记',
        sourceUrl: 'https://www.xiaohongshu.com/explore/demo',
        platform: 'xiaohongshu',
        author: '作者',
        content: '正文内容',
        summary: '摘要内容',
        tags: const ['小红书', '剪藏'],
        attachments: const [
          'https://cdn.example.com/cover.jpg',
          'https://cdn.example.com/video.mp4',
        ],
      );

      expect(markdown, contains('title: "小红书测试笔记"'));
      expect(markdown, contains('source_platform: "xiaohongshu"'));
      expect(markdown, contains('category: "小红书"'));
      expect(markdown, contains('tags: ["小红书", "剪藏"]'));
      expect(markdown, contains('attachment_details:'));
      expect(markdown, contains('type: "image"'));
      expect(markdown, contains('type: "video"'));
      expect(markdown, contains('storage: "remote"'));
      expect(markdown, contains('![](https://cdn.example.com/cover.jpg)'));
      expect(
        markdown,
        isNot(contains('![](https://cdn.example.com/video.mp4)')),
      );
      expect(
        markdown,
        contains('- [video.mp4](https://cdn.example.com/video.mp4)'),
      );
      expect(
        markdown,
        contains(
          '[https://www.xiaohongshu.com/explore/demo](https://www.xiaohongshu.com/explore/demo)',
        ),
      );
    },
  );

  test('buildMdAllMarkdown escapes YAML frontmatter safely', () {
    final markdown = buildMdAllMarkdown(
      title: '他说 "mdAll: 好用"',
      sourceUrl: 'https://example.com/a?title="mdAll"',
      platform: 'manual',
      author: '作者: Eddie',
      content: '正文',
      summary: '第一行\n第二行: 带冒号',
      tags: const ['AI "整理"', '链接:测试'],
      attachments: const ['https://cdn.example.com/a.jpg?token="x"'],
    );
    final frontmatter = markdown.split('---')[1].trim();
    final yaml = loadYaml(frontmatter) as YamlMap;

    expect(yaml['title'], '他说 "mdAll: 好用"');
    expect(yaml['source_url'], 'https://example.com/a?title="mdAll"');
    expect(yaml['author'], '作者: Eddie');
    expect(yaml['summary'], '第一行\n第二行: 带冒号');
    expect((yaml['tags'] as YamlList).first, 'AI "整理"');
    expect(
      (yaml['attachments'] as YamlList).first,
      'https://cdn.example.com/a.jpg?token="x"',
    );
  });

  test('renderMarkdownTemplate replaces note placeholders', () {
    final rendered = renderMarkdownTemplate(
      template: '''
---
title: {{title}}
tags: {{tags_yaml}}
content_type: {{content_type}}
attachments: {{attachments_yaml}}
attachment_details: {{attachment_details_yaml}}
---
# {{title}}
{{summary}}
{{category}}
{{content}}
{{gallery}}
{{attachments}}
{{source_url}}
''',
      title: '模板笔记',
      sourceUrl: 'https://example.com/a',
      platform: 'web',
      author: '作者',
      content: '正文',
      summary: '摘要',
      tags: const ['模板', '剪藏'],
      attachments: const [
        'https://cdn.example.com/a.jpg',
        'https://cdn.example.com/a.mp4',
      ],
      now: DateTime(2026, 1, 2, 3, 4, 5),
    );

    expect(rendered, contains('# 模板笔记'));
    expect(rendered, contains('网页'));
    expect(rendered, contains('tags: ["模板", "剪藏"]'));
    expect(rendered, contains('content_type: clipping'));
    expect(rendered, contains('attachment_details:'));
    expect(rendered, contains('type: "image"'));
    expect(rendered, contains('type: "video"'));
    expect(rendered, contains('![](https://cdn.example.com/a.jpg)'));
    expect(rendered, contains('- [a.mp4](https://cdn.example.com/a.mp4)'));
    expect(rendered, contains('https://example.com/a'));
  });

  test('loadMarkdownTemplateForPlatform prefers platform template', () async {
    final dir = await Directory.systemTemp.createTemp('mdall-template-');
    addTearDown(() => dir.delete(recursive: true));
    await Directory('${dir.path}/Templates').create(recursive: true);
    await File('${dir.path}/Templates/default.md').writeAsString('default');
    await File('${dir.path}/Templates/xiaohongshu.md').writeAsString('xhs');

    expect(
      markdownTemplateCandidates('xiaohongshu').first,
      'Templates/xiaohongshu.md',
    );
    expect(await loadMarkdownTemplateForPlatform(dir, 'xiaohongshu'), 'xhs');
    expect(await loadMarkdownTemplateForPlatform(dir, 'unknown'), 'default');
  });

  test('buildBlankMarkdownNote creates an editable manual note scaffold', () {
    final markdown = buildBlankMarkdownNote('未命名笔记');

    expect(markdown, contains('title: "未命名笔记"'));
    expect(markdown, contains('source_platform: "manual"'));
    expect(markdown, contains('tags: ["手写笔记"]'));
    expect(markdown, contains('# 未命名笔记'));
    expect(markdown, contains('## 正文'));
    expect(markdown, contains('- 手动输入或本地文件'));
  });

  test('mdAllVaultFolders includes capture, workflow and backup locations', () {
    final folders = mdAllVaultFolders();

    expect(folders, contains('Inbox'));
    expect(folders, contains('Clippings/Xiaohongshu'));
    expect(folders, contains('Attachments'));
    expect(folders, contains('Workflows'));
    expect(folders, contains('Logs'));
    expect(folders, contains('Backups'));
    expect(folders.length, folders.toSet().length);
  });

  test('Vault list loads a practical searchable note window', () {
    expect(maxLoadedVaultNotes, greaterThanOrEqualTo(500));
    final appSource = File('lib/main.dart').readAsStringSync();
    expect(appSource, contains('Vault 笔记'));
    expect(appSource, isNot(contains('files.take(60)')));
  });

  test(
    'ensureTemplateReadme creates guide without overwriting user edits',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'mdall-template-readme-',
      );
      addTearDown(() => dir.delete(recursive: true));

      final created = await ensureTemplateReadme(dir);
      expect(created.path, endsWith('Templates/README.md'));
      expect(await created.readAsString(), contains('{{title}}'));
      expect(await created.readAsString(), contains('Templates/default.md'));

      await created.writeAsString('user template notes');
      final second = await ensureTemplateReadme(dir);

      expect(second.path, created.path);
      expect(await second.readAsString(), 'user template notes');
    },
  );

  test(
    'isUserMarkdownNoteFile hides support markdown from note list',
    () async {
      final dir = await Directory.systemTemp.createTemp('mdall-note-filter-');
      addTearDown(() => dir.delete(recursive: true));

      File file(String relative) {
        final item = File('${dir.path}/$relative');
        item.parent.createSync(recursive: true);
        item.writeAsStringSync('# Test');
        return item;
      }

      expect(isUserMarkdownNoteFile(dir, file('Inbox/note.md')), isTrue);
      expect(
        isUserMarkdownNoteFile(dir, file('Clippings/Xiaohongshu/note.md')),
        isTrue,
      );
      expect(isUserMarkdownNoteFile(dir, file('Templates/README.md')), isFalse);
      expect(isUserMarkdownNoteFile(dir, file('Workflows/demo.md')), isFalse);
      expect(isUserMarkdownNoteFile(dir, file('Logs/diagnostic.md')), isFalse);
      expect(isUserMarkdownNoteFile(dir, file('Backups/readme.md')), isFalse);
      expect(isUserMarkdownNoteFile(dir, file('Archive/old.md')), isFalse);
      expect(isUserMarkdownNoteFile(dir, file('Trash/deleted.md')), isFalse);
      expect(isUserMarkdownNoteFile(dir, file('Inbox/note.txt')), isFalse);
    },
  );

  test('safeMarkdownFileStem creates portable markdown file names', () {
    expect(safeMarkdownFileStem('小红书: "咖啡/甜点" * 清单?'), '小红书- -咖啡-甜点- - 清单-');
    expect(safeMarkdownFileStem('   '), 'mdAll-note');
    expect(safeMarkdownFileStem('a' * 120).length, 80);
  });

  test(
    'renderVaultNoteRelativePath follows configurable path rules safely',
    () {
      final markdown = buildMdAllMarkdown(
        title: '咖啡/甜点',
        sourceUrl: 'https://www.xiaohongshu.com/explore/demo',
        platform: 'xiaohongshu',
        author: '作者',
        content: '正文',
        summary: '摘要',
        tags: const ['咖啡', '小红书'],
        attachments: const [],
      );
      final now = DateTime(2026, 6, 22, 8, 9, 10);

      expect(
        renderVaultNoteRelativePath(
          pattern: defaultNotePathPattern,
          fallbackFolder: 'Clippings/Xiaohongshu',
          title: '咖啡/甜点',
          markdown: markdown,
          now: now,
        ),
        p.join('Clippings', 'Xiaohongshu', '20260622-080910-咖啡-甜点.md'),
      );
      expect(
        renderVaultNoteRelativePath(
          pattern: '{platform}/{year}/{month}/{first_tag}-{title}',
          fallbackFolder: 'Inbox',
          title: '咖啡/甜点',
          markdown: markdown,
          now: now,
        ),
        p.join('xiaohongshu', '2026', '06', '咖啡-咖啡-甜点.md'),
      );
      final pdfMarkdown = buildMdAllMarkdown(
        title: '报告',
        sourceUrl: '',
        platform: 'file',
        contentType: 'pdf',
        author: '',
        content: '正文',
        summary: '摘要',
        tags: const ['PDF'],
        attachments: const [],
      );
      expect(
        renderVaultNoteRelativePath(
          pattern: '{type}/{year}/{title}',
          fallbackFolder: 'Documents',
          title: '报告',
          markdown: pdfMarkdown,
          now: now,
        ),
        p.join('pdf', '2026', '报告.md'),
      );
      expect(
        normalizedNotePathPattern('../bad/{title}'),
        defaultNotePathPattern,
      );
      expect(importedFilesContentType({'video'}), 'video');
      expect(importedFilesContentType({'pdf', 'image'}), 'mixed_import');
      expect(normalizedContentType('Video Import!'), 'video_import');
    },
  );

  test('safeAttachmentFileName keeps extensions while cleaning file names', () {
    expect(safeAttachmentFileName('/tmp/小红书: 图片/封面?.jpg'), '封面-.jpg');
    expect(safeAttachmentFileName('/tmp/.hidden'), '.hidden');
    expect(safeAttachmentFileName('/tmp/   .pdf'), 'mdAll-note.pdf');
    expect(safeAttachmentFileName('/tmp/${'a' * 120}.pdf').length, 84);
  });

  test('markdownTitleForShare prefers current markdown title', () {
    expect(
      markdownTitleForShare(
        '---\ntitle: "旧 Frontmatter"\n---\n# 新编辑标题\n正文',
        '列表旧标题',
      ),
      '新编辑标题',
    );
    expect(
      markdownTitleForShare('---\ntitle: "Frontmatter 标题"\n---\n正文', '旧标题'),
      'Frontmatter 标题',
    );
    expect(markdownTitleForShare('正文', '  '), 'mdAll-note');
  });

  test('noteLocationActionLabel matches platform behavior', () {
    expect(noteLocationActionLabel(isMacOS: true), '在 Finder 定位');
    expect(noteLocationActionLabel(isMacOS: false), '复制笔记路径');
  });

  test('platformFromUrl recognizes domestic clipping platforms', () {
    expect(platformFromUrl('https://www.zhihu.com/question/1'), 'zhihu');
    expect(platformFromUrl('https://v.douyin.com/demo'), 'douyin');
    expect(
      platformFromUrl('https://www.xiaoyuzhoufm.com/episode/1'),
      'xiaoyuzhou',
    );
    expect(platformFromUrl('https://b23.tv/demo'), 'bilibili');
    expect(platformFromUrl('https://weibo.com/123'), 'weibo');
    expect(platformFromUrl('https://www.douban.com/note/1'), 'douban');
    expect(platformFromUrl('https://web.okjike.com/originalPost/1'), 'jike');
    expect(captureFolderForPlatform('zhihu'), 'Clippings/Zhihu');
    expect(captureFolderForPlatform('douyin'), 'Clippings/Douyin');
    expect(captureFolderForPlatform('xiaoyuzhou'), 'Clippings/Xiaoyuzhou');
    expect(captureFolderForPlatform('xiaohongshu'), 'Clippings/Xiaohongshu');
    expect(captureFolderForPlatform('wechat_article'), 'Clippings/WeChat');
  });

  test('firstUrlInText extracts links from social share text', () {
    expect(
      firstUrlInText(
        '我分享了一篇小红书笔记 https://www.xiaohongshu.com/explore/demo ，很好看',
      ),
      'https://www.xiaohongshu.com/explore/demo',
    );
    expect(
      firstUrlInText('复制这条抖音口令 https://v.douyin.com/abc/。'),
      'https://v.douyin.com/abc/',
    );
    expect(firstUrlInText('没有链接的普通正文'), isNull);
    expect(
      urlsInText(
        '先看 https://example.com/a。 再看 https://www.zhihu.com/question/1 ，重复 https://example.com/a。',
      ),
      ['https://example.com/a', 'https://www.zhihu.com/question/1'],
    );
    expect(
      normalizeSourceUrlForDuplicateCheck('https://example.com/a#section'),
      'https://example.com/a',
    );
  });

  test('normalizeSharedText removes blank and duplicate share lines', () {
    expect(
      normalizeSharedText([
        '标题\n\nhttps://example.com/a\nhttps://example.com/a',
        '  标题  \n正文',
      ]),
      '标题\nhttps://example.com/a\n正文',
    );
  });

  test('clipboard payload helpers split text and file inputs', () {
    final payload = {
      'texts': [' https://example.com/a ', '', null],
      'files': [' /tmp/shot.png ', '/tmp/doc.pdf', ''],
    };

    expect(clipboardPayloadTextItems(payload), ['https://example.com/a']);
    expect(clipboardPayloadFilePaths(payload), [
      '/tmp/shot.png',
      '/tmp/doc.pdf',
    ]);
    expect(clipboardPayloadHasContent(payload), isTrue);
    expect(
      clipboardCaptureResultNotice(text: 'hello', fileCount: 2),
      '剪贴板文字和 2 个附件已进入整理队列',
    );
    expect(
      clipboardCaptureResultNotice(text: '', fileCount: 1),
      '剪贴板 1 个附件已进入导入队列',
    );
  });

  test('web clipping candidate prefers typed URL then clipboard URL', () {
    expect(
      webClipUrlCandidate(
        typedText: '笔记 https://www.xiaohongshu.com/explore/demo',
        clipboardText: 'https://example.com/clipboard',
      ),
      'https://www.xiaohongshu.com/explore/demo',
    );
    expect(
      webClipUrlCandidate(
        typedText: '普通文字',
        clipboardText: '复制链接 https://www.zhihu.com/question/1。',
      ),
      'https://www.zhihu.com/question/1',
    );
    expect(
      webClipUrlCandidate(typedText: '普通文字', clipboardText: '也没有链接'),
      isNull,
    );
  });

  test('capture preflight copy describes detected text and file actions', () {
    expect(
      capturePreflightTitleForText('看这个 https://example.com/a'),
      '检测到网页链接',
    );
    expect(
      capturePreflightActionForText('看这个 https://example.com/a'),
      '是否进行全文采集？',
    );
    expect(
      capturePreflightTitleForText(
        'https://example.com/a https://example.com/b',
      ),
      '检测到 2 个链接',
    );
    expect(capturePreflightTitleForText('普通想法'), '检测到一段文字');
    expect(
      capturePreflightFileSummary([
        '/tmp/a.jpg',
        '/tmp/b.mp4',
        '/tmp/c.m4a',
        '/tmp/d.pdf',
        '/tmp/e.zip',
      ]),
      '1 张图片、1 段音频、1 个视频、1 个文档/表格、1 个附件',
    );
    expect(capturePreflightFilesCanExtractText(['/tmp/a.jpg']), isTrue);
    expect(capturePreflightFilesCanExtractText(['/tmp/archive.zip']), isFalse);
  });

  test('capture duplicate key suppresses recent duplicate clips', () {
    const shared = '标题\nhttps://www.xiaohongshu.com/explore/demo\n正文补充';
    final key = captureDedupKey(shared);
    final now = DateTime(2026, 6, 22, 12);

    expect(key, 'https://www.xiaohongshu.com/explore/demo');
    expect(
      captureRecentlyCompleted(
        key: key,
        lastKey: key,
        lastAt: now.subtract(const Duration(minutes: 2)),
        now: now,
      ),
      isTrue,
    );
    expect(
      captureRecentlyCompleted(
        key: key,
        lastKey: key,
        lastAt: now.subtract(const Duration(minutes: 4)),
        now: now,
      ),
      isFalse,
    );
  });

  test(
    'shared media split keeps both text and files from mixed Android shares',
    () {
      final items = [
        SharedMediaFile(
          path: '小红书链接\nhttps://www.xiaohongshu.com/explore/demo',
          type: SharedMediaType.text,
        ),
        SharedMediaFile(
          path: 'https://example.com/a',
          type: SharedMediaType.url,
        ),
        SharedMediaFile(path: '/tmp/photo.jpg', type: SharedMediaType.image),
        SharedMediaFile(
          path: 'content://media/external/images/media/42',
          type: SharedMediaType.image,
        ),
        SharedMediaFile(path: '/tmp/video.mp4', type: SharedMediaType.video),
        SharedMediaFile(path: '   ', type: SharedMediaType.file),
      ];

      expect(
        normalizeSharedText(sharedMediaTextItems(items)),
        '小红书链接\nhttps://www.xiaohongshu.com/explore/demo\nhttps://example.com/a',
      );
      expect(sharedTextContentItems(sharedMediaTextItems(items)), [
        '小红书链接\nhttps://www.xiaohongshu.com/explore/demo',
        'https://example.com/a',
      ]);
      expect(sharedMediaFilePaths(items), [
        '/tmp/photo.jpg',
        'content://media/external/images/media/42',
        '/tmp/video.mp4',
      ]);
      expect(
        sharedTextFilePaths([
          'file:///sdcard/Download/mdall-share-test.txt',
          '/sdcard/Download/local.pdf',
          'content://media/external/images/media/42',
          'https://example.com/page',
        ]),
        [
          '/sdcard/Download/mdall-share-test.txt',
          '/sdcard/Download/local.pdf',
          'content://media/external/images/media/42',
        ],
      );
      expect(
        androidShareSourceUrl('batch 42/照片'),
        'mdall://android-share/batch-42-',
      );
      expect(
        isAndroidSharePath('content://media/external/images/media/42'),
        isTrue,
      );
      expect(isAndroidSharePath('file:///sdcard/Download/a.txt'), isTrue);
      expect(isAndroidSharePath('/sdcard/Download/a.txt'), isTrue);
      expect(isAndroidSharePath('https://example.com/a.txt'), isFalse);
      expect(
        androidShareImportUri('/sdcard/Download/a.txt'),
        'file:///sdcard/Download/a.txt',
      );
    },
  );

  test('Android shared file imports keep a traceable source URL', () {
    final source = File('lib/main.dart').readAsStringSync();
    final handler = RegExp(
      r'Future<void> _handleSharedMedia[\s\S]*?Future<void> _toggleRecording',
    ).firstMatch(source)!.group(0)!;
    final importer = RegExp(
      r'Future<void> _importFilePaths[\s\S]*?bool _shouldAutoExtractImportedFile',
    ).firstMatch(source)!.group(0)!;

    expect(handler, contains('androidShareSourceUrl'));
    expect(handler, contains('sourceUrl: sourceUrl'));
    expect(importer, contains('String sourceUrl ='));
    expect(importer, contains('sourceUrl: sourceUrl'));
  });

  test('example Xiaohongshu share text extracts the note URL and platform', () {
    const shared =
        '【示例公开笔记 | 小红书】 https://www.xiaohongshu.com/discovery/item/600000000000000000000001?source=share';
    final url = firstUrlInText(shared);

    expect(
      url,
      'https://www.xiaohongshu.com/discovery/item/600000000000000000000001?source=share',
    );
    expect(platformFromUrl(url!), 'xiaohongshu');
    expect(taskLabelForTextInput(shared), '小红书剪藏');
  });

  test('Android process text entry is declared and bridged to Flutter', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final activityBlock = RegExp(
      r'<activity[\s\S]*?</activity>',
    ).firstMatch(manifest)!.group(0)!;
    expect(activityBlock, contains('android.intent.action.PROCESS_TEXT'));
    expect(activityBlock, contains('android:mimeType="text/plain"'));

    final mainActivity = File(
      'android/app/src/main/kotlin/com/mdall/app/MainActivity.kt',
    ).readAsStringSync();
    expect(mainActivity, contains('mdall/process_text'));
    expect(mainActivity, contains('mdall/clipboard'));
    expect(mainActivity, contains('ClipboardManager'));
    expect(mainActivity, contains('readClipboardPayload'));
    expect(mainActivity, contains('takeInitialText'));
    expect(mainActivity, contains('copyContentUri'));
    expect(mainActivity, contains('copySharedUri'));
    expect(mainActivity, contains('copySharedUriToCache'));
    expect(mainActivity, contains('"file" ->'));
    expect(mainActivity, contains('invokeMethod("processText"'));
  });

  test('macOS clipboard channel reads text files and images', () {
    final appDelegate = File(
      'macos/Runner/AppDelegate.swift',
    ).readAsStringSync();

    expect(appDelegate, contains('mdall/clipboard'));
    expect(appDelegate, contains('NSPasteboard.general'));
    expect(appDelegate, contains('readClipboardPayload'));
    expect(appDelegate, contains('firstClipboardImage'));
    expect(appDelegate, contains('saveClipboardImage'));
    expect(appDelegate, contains('FlutterMethodChannel'));
  });

  test(
    'platform permission declarations cover recording media and vault access',
    () {
      final manifest = File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync();
      expect(manifest, contains('android.permission.INTERNET'));
      expect(manifest, contains('android.permission.CAMERA'));
      expect(manifest, contains('android.permission.RECORD_AUDIO'));
      expect(manifest, contains('android.permission.READ_MEDIA_IMAGES'));
      expect(manifest, contains('android.permission.READ_MEDIA_VIDEO'));
      expect(
        manifest,
        contains('android.permission.READ_MEDIA_VISUAL_USER_SELECTED'),
      );
      expect(manifest, contains('android.permission.READ_MEDIA_AUDIO'));
      expect(manifest, contains('android.permission.READ_EXTERNAL_STORAGE'));
      expect(manifest, contains('android.hardware.camera'));
      expect(manifest, contains('android.hardware.microphone'));
      expect(manifest, contains('android:required="false"'));

      final appSource = File('lib/main.dart').readAsStringSync();
      expect(appSource, contains('Permission.storage'));
      expect(appSource, contains('提前请求权限'));

      final infoPlist = File('macos/Runner/Info.plist').readAsStringSync();
      expect(infoPlist, contains('NSMicrophoneUsageDescription'));
      expect(infoPlist, contains('NSDocumentsFolderUsageDescription'));
      expect(infoPlist, contains('NSDownloadsFolderUsageDescription'));

      final releaseEntitlements = File(
        'macos/Runner/Release.entitlements',
      ).readAsStringSync();
      final xcodeProject = File(
        'macos/Runner.xcodeproj/project.pbxproj',
      ).readAsStringSync();
      expect(
        releaseEntitlements,
        contains('com.apple.security.device.audio-input'),
      );
      expect(
        releaseEntitlements,
        contains('com.apple.security.files.user-selected.read-write'),
      );
      expect(
        releaseEntitlements,
        contains('com.apple.security.network.client'),
      );
      expect(releaseEntitlements, isNot(contains('get-task-allow')));
      expect(
        xcodeProject,
        contains('CODE_SIGN_INJECT_BASE_ENTITLEMENTS = NO;'),
      );
    },
  );

  test('permissionStatusLabel keeps user-facing permission copy clear', () {
    expect(permissionStatusLabel(PermissionStatus.granted), '已允许');
    expect(permissionStatusLabel(PermissionStatus.limited), '部分允许');
    expect(permissionStatusLabel(PermissionStatus.denied), '未允许');
    expect(
      permissionStatusLabel(PermissionStatus.permanentlyDenied),
      '需到系统设置开启',
    );
    expect(permissionStatusLabel(PermissionStatus.restricted), '受系统限制');
  });

  test('processing task helpers keep normal mode concise and retryable', () {
    expect(taskLabelForTextInput('https://www.zhihu.com/question/1'), '知乎剪藏');
    expect(taskLabelForFiles(['/tmp/a.pdf', '/tmp/b.jpg']), '导入 2 个文件');
    expect(taskStatusLabel(ProcessingTaskStatus.failed), '失败');
    expect(taskStatusIcon(ProcessingTaskStatus.running), Symbols.sync);
    expect(readableTaskError(Exception('network down')), 'network down');

    final task = ProcessingTask(
      id: '1',
      label: '知乎剪藏',
      kind: 'text',
      payload: 'https://www.zhihu.com/question/1',
      status: ProcessingTaskStatus.failed,
      error: 'HTTP 500',
      createdAt: DateTime(2026),
    );

    expect(taskStatusNotice(task), '知乎剪藏失败：HTTP 500');

    final completedTask = ProcessingTask(
      id: '1',
      label: '知乎剪藏',
      kind: 'text',
      payload: 'https://www.zhihu.com/question/1',
      status: ProcessingTaskStatus.failed,
      error: 'HTTP 500',
      createdAt: DateTime(2026),
      completedAt: DateTime(2026, 1, 1, 0, 0, 8),
    );
    final details = processingTaskDetailLines(completedTask, [
      WorkflowRunDiagnostic(
        workflowName: '知乎工作流',
        ok: false,
        stage: '成功规则',
        message: '返回 JSON 没有正文',
        statusCode: 200,
        createdAt: DateTime(2026),
      ),
    ]);

    expect(details.map((line) => line.key), containsAll(['类型', '错误', '诊断']));
    expect(details.firstWhere((line) => line.key == '类型').value, '文本/链接');
    expect(details.firstWhere((line) => line.key == '耗时').value, '8 秒');
    expect(details.firstWhere((line) => line.key == '错误').warning, isTrue);
    expect(
      details.firstWhere((line) => line.key == '诊断').value,
      contains('知乎工作流 · 成功规则 HTTP 200'),
    );
    expect(
      processingTaskFilesLabel([
        '/tmp/a.pdf',
        '/tmp/b.jpg',
        '/tmp/c.png',
        '/tmp/d.mp4',
      ]),
      'a.pdf、b.jpg、c.png 等 4 个文件',
    );
    expect(compactTaskPayload('  a\n\nb  '), 'a b');
  });

  test('preferredAiTitle keeps useful fallback when AI title is weak', () {
    expect(preferredAiTitle('AI 生成标题', '原标题'), 'AI 生成标题');
    expect(preferredAiTitle('', '原标题'), '原标题');
    expect(preferredAiTitle('未命名', '原标题'), '原标题');
    expect(preferredAiTitle('很长' * 30, '原标题').characters.length, 40);
  });

  test('README explains setup and third-party data handling', () {
    final readme = File('README.md').readAsStringSync();

    expect(readme, contains('flutter pub get'));
    expect(readme, contains('flutter run -d macos'));
    expect(readme, contains('数据和隐私'));
    expect(readme, contains('第三方服务'));
    expect(readme, contains('docs/RELEASE_PROCESS.md'));
    final appSource = File('lib/main.dart').readAsStringSync();
    expect(appSource, contains('生成后自动 AI 整理'));
    expect(appSource, contains('应用到字段映射'));
    expect(appSource, contains('原始返回预览'));
    expect(appSource, contains('_drainProcessingQueue'));
    expect(appSource, contains('_taskQueue.removeAt(0)'));
  });

  test('recording pipeline saves first then prepares AI review', () {
    final source = File('lib/main.dart').readAsStringSync();
    final method = RegExp(
      r'Future<void> _processStoppedRecording[\s\S]*?Future<void> _pickFiles',
    ).firstMatch(source)!.group(0)!;

    expect(method, contains("_saveMarkdown('Audio'"));
    expect(method, contains('_prepareAiReviewForSavedNote'));
    expect(method, contains('fallbackTags: fallbackTags'));
    expect(method, contains("contentType: 'audio_recording'"));
  });

  test('delivery refresh script keeps release artifacts unambiguous', () {
    final script = File('scripts/refresh_deliverables.sh').readAsStringSync();

    expect(script, isNot(contains(r'mdAll-macOS-${ARTIFACT_VERSION}.zip')));
    expect(script, isNot(contains('MAC_ZIP')));
    expect(script, contains('macos_artifact=macOS/mdAll.app'));
    expect(script, contains(r'mdAll-Android-${ARTIFACT_VERSION}.apk'));
    expect(script, contains('RELEASE_MANIFEST.txt'));
    expect(script, contains('app_name=mdAll'));
    expect(script, contains('macos_install_name=mdAll.app'));
    expect(script, contains('macos_bundle_id=com.mdall.app'));
    expect(script, contains('android_application_id=com.mdall.app'));
    expect(script, isNot(contains('rm -rf')));
    expect(script, contains('Output already exists'));
    expect(script, contains('PROJECT_README.md'));
    expect(script, contains('.sha256'));
  });

  test('release build script runs verification build and delivery refresh', () {
    final script = File('scripts/release_build.sh').readAsStringSync();

    expect(script, contains(r'"$FLUTTER" test'));
    expect(script, contains('analyze --fatal-infos'));
    expect(script, contains('build macos --release'));
    expect(script, contains('build apk --release'));
    expect(script, contains('codesign -d --entitlements'));
    expect(script, contains('get-task-allow'));
    expect(script, contains(r'"$AAPT" dump badging'));
    expect(script, contains("package: name='com.mdall.app'"));
    expect(script, contains("application-label:'mdAll'"));
    expect(
      script,
      contains("uses-feature-not-required: name='android.hardware.microphone'"),
    );
    expect(script, contains('refresh_deliverables.sh'));
    expect(script, contains('mdall_app_analyze'));
  });

  test('defaultApiTemplates keeps Xiaohongshu as the only built-in preset', () {
    final templates = defaultApiTemplates();
    final platforms = templates.map((template) => template.platform).toSet();

    expect(platforms, {'xiaohongshu'});
    expect(
      templates.every((template) => template.endpoint.startsWith('https://')),
      isTrue,
    );
    expect(templates.single.name, '小红书笔记提取');
  });

  test('xiaohongshu built-in template maps API JSON into markdown payload', () {
    final template = defaultApiTemplates().firstWhere(
      (item) => item.platform == 'xiaohongshu',
    );
    final response = {
      'code': 200,
      'title': '咖啡店打卡',
      'desc': '这是一篇小红书正文',
      'nickname': 'Eddie',
      'data': [
        {'urlDefault': 'https://cdn.example.com/xhs-1.jpg'},
        {'urlDefault': 'https://cdn.example.com/xhs-2.webp'},
      ],
      'video': [
        {'masterUrl': 'https://cdn.example.com/xhs-video.mp4'},
      ],
    };
    expect(apiTemplateResponseLooksSuccessful(template, response), isTrue);
    final mapped = mapApiTemplateResponse(
      template,
      response,
      sourceUrl: 'https://www.xiaohongshu.com/explore/demo',
    );

    expect(mapped['title'], '咖啡店打卡');
    expect(mapped['content'], '这是一篇小红书正文');
    expect(mapped['author'], 'Eddie');
    expect(
      mapped['attachments'],
      containsAll([
        'https://cdn.example.com/xhs-1.jpg',
        'https://cdn.example.com/xhs-2.webp',
        'https://cdn.example.com/xhs-video.mp4',
      ]),
    );

    final markdown = buildMdAllMarkdown(
      title: mapped['title'] as String,
      sourceUrl: mapped['source_url'] as String,
      platform: template.platform,
      author: mapped['author'] as String,
      content: mapped['content'] as String,
      summary: '摘要',
      tags: const ['小红书'],
      attachments: (mapped['attachments'] as List).cast<String>(),
    );

    expect(markdown, contains('![](https://cdn.example.com/xhs-1.jpg)'));
    expect(markdown, contains('- [xhs-video.mp4]'));
  });

  test('built-in API templates can expand into editable workflow drafts', () {
    final template = defaultApiTemplates().firstWhere(
      (item) => item.platform == 'xiaohongshu',
    );
    final draft = apiTemplateWorkflowDraft(template);

    expect(draft.name, '小红书笔记提取');
    expect(draft.method, 'GET');
    expect(draft.endpoint, template.endpoint);
    expect(draft.queryParams['id'], 'paste-api-id-here');
    expect(draft.queryParams['key'], 'paste-api-key-here');
    expect(draft.queryParams['url'], '{url_apihz}');
    expect(draft.fields['title'], 'title');
    expect(draft.fields['source_url'], contains('source_url'));
    expect(draft.inputKinds, {'link'});

    final rendered = renderWorkflowQueryParams(
      draft.queryParams,
      'https://www.xiaohongshu.com/explore/demo?a=1&b=2',
    );
    expect(
      rendered['url'],
      'https://www.xiaohongshu.com/explore/demo?a=1<>b=2',
    );
  });

  test('built-in template success rules reuse workflow rule syntax', () {
    final template = ApiTemplate(
      name: '嵌套返回',
      platform: 'demo',
      endpoint: 'https://api.example.com/demo',
      description: '测试成功规则',
      successRule: 'HTTP 2xx && exists(response.data.title)',
      fields: const {'title': 'data.title'},
    );

    expect(
      apiTemplateResponseLooksSuccessful(template, {
        'data': {'title': '标题'},
      }, statusCode: 200),
      isTrue,
    );
    expect(
      apiTemplateResponseLooksSuccessful(template, {
        'data': {'desc': '正文'},
      }, statusCode: 200),
      isFalse,
    );
  });

  test('editorUsesSplitPreview keeps the editor single-pane by default', () {
    expect(editorUsesSplitPreview(739), isFalse);
    expect(editorUsesSplitPreview(740), isFalse);
    expect(editorUsesSplitPreview(1280), isFalse);
  });

  test('inbox selection keeps list visible on wide screens', () {
    expect(
      mdAllResponsiveLayoutForWidth(719),
      MdAllResponsiveLayout.mobileSinglePane,
    );
    expect(shouldUseInlineSideMenu(719), isFalse);
    expect(shouldOpenEditorOnInboxSelect(719), isTrue);
    expect(
      mdAllResponsiveLayoutForWidth(980),
      MdAllResponsiveLayout.noteEditorTwoPane,
    );
    expect(shouldUseDesktopWorkspace(980), isTrue);
    expect(shouldUseInlineSideMenu(980), isFalse);
    expect(shouldUseThreeColumnLayout(980), isFalse);
    expect(shouldOpenEditorOnInboxSelect(980), isTrue);
    expect(shouldOpenEditorOnInboxSelect(1179), isTrue);
    expect(
      mdAllResponsiveLayoutForWidth(1180),
      MdAllResponsiveLayout.threeColumn,
    );
    expect(shouldUseDesktopWorkspace(1180), isTrue);
    expect(shouldUseInlineSideMenu(1180), isTrue);
    expect(shouldUseThreeColumnLayout(1180), isTrue);
    expect(shouldOpenEditorOnInboxSelect(1180), isFalse);
  });

  test('desktop inbox uses an Evernote-style three column shell', () {
    final source = File('lib/main.dart').readAsStringSync();
    final desktopShell = RegExp(
      r'Widget _desktopShell\(\)[\s\S]*?Widget _mobileShell\(\)',
    ).firstMatch(source)!.group(0)!;
    final macShell = RegExp(
      r'class _MacInboxEditorShell[\s\S]*?class _ColumnResizer',
    ).firstMatch(source)!.group(0)!;

    expect(desktopShell, contains('shouldUseInlineSideMenu('));
    expect(desktopShell, contains('if (useInlineSideMenu)'));
    expect(desktopShell, contains('_SideMenu('));
    expect(desktopShell, contains('_MacInboxEditorShell('));
    expect(desktopShell, contains('final useNoteEditorShell'));
    expect(desktopShell, contains('editor: _EditorView('));
    expect(desktopShell, contains('embedded: true'));
    expect(desktopShell, contains('initialListWidth: _macArticleListWidth'));
    expect(
      desktopShell,
      contains('onListWidthChanged: _setMacArticleListWidth'),
    );
    expect(macShell, contains('Row('));
    expect(macShell, contains('SizedBox(width: _listWidth'));
    expect(macShell, contains('_ColumnResizer('));
    expect(macShell, contains('Expanded(child: widget.editor)'));
    expect(macShell, contains('widget.onSelect(item)'));
    expect(source, contains("key: 'mac_article_list_width'"));
  });

  test('editor empty state keeps user actions clear', () {
    expect(editorNoNoteSelectedNotice('保存'), '请先打开一篇笔记，再保存 Markdown');
    final appSource = File('lib/main.dart').readAsStringSync();
    expect(appSource, contains('请从笔记列表中选择'));
    expect(appSource, contains('视觉模式会按块渲染'));
    expect(appSource, contains('直接编辑 Markdown 正文'));
    expect(appSource, contains('class AppFlowyMarkdownBodyEditor'));
    expect(appSource, contains('af.AppFlowyEditor'));
    expect(appSource, contains('markdownToDocument'));
    expect(appSource, contains('documentToMarkdown'));
    expect(appSource, contains('添加段落'));
    expect(appSource, contains('_PendingAiReviewBanner'));
    expect(appSource, contains('AI 整理结果待确认'));
    expect(appSource, contains('确认并写入'));
    expect(appSource, contains('AbsorbPointer'));
    expect(appSource, contains('opacity: enabled ? 1 : 0.45'));
    expect(appSource, contains('onOcrAllImages'));
    expect(appSource, contains('onOcrImage'));
    expect(appSource, contains('识别全部图片'));
    expect(appSource, contains('图片 OCR 已写入 Markdown'));
    expect(appSource, contains("inputKind: 'image'"));
    expect(appSource, contains('applyToolbarCommand'));
    expect(appSource, contains('appFlowyInlineAttributesForCommand'));
    expect(appSource, contains('appFlowyEditorKey.currentState'));
  });

  test('AppFlowy toolbar attribute mapping covers inline commands', () {
    expect(
      appFlowyInlineAttributesForCommand(
        const MarkdownInsertCommand(before: '**', after: '**'),
      ),
      containsPair(af.BuiltInAttributeKey.bold, true),
    );
    expect(
      appFlowyInlineAttributesForCommand(
        const MarkdownInsertCommand(before: '*', after: '*'),
      ),
      containsPair(af.BuiltInAttributeKey.italic, true),
    );
    expect(
      appFlowyInlineAttributesForCommand(
        const MarkdownInsertCommand(before: '[', after: '](https://)'),
      ),
      containsPair(af.BuiltInAttributeKey.href, 'https://'),
    );
    expect(
      appFlowyInlineAttributesForCommand(
        const MarkdownInsertCommand(before: '- ', after: ''),
      ),
      isNull,
    );
    expect(
      appFlowyBlockTypeForCommand(
        const MarkdownInsertCommand(before: '## ', after: ''),
      ),
      af.HeadingBlockKeys.type,
    );
    expect(
      appFlowyBlockTypeForCommand(
        const MarkdownInsertCommand(before: '- ', after: ''),
      ),
      af.BulletedListBlockKeys.type,
    );
    expect(
      appFlowyBlockTypeForCommand(
        const MarkdownInsertCommand(before: '- [ ] ', after: ''),
      ),
      af.TodoListBlockKeys.type,
    );
    expect(
      appFlowyBlockTypeForCommand(
        const MarkdownInsertCommand(before: '> ', after: ''),
      ),
      af.QuoteBlockKeys.type,
    );
    expect(
      appFlowyBlockTypeForCommand(
        const MarkdownInsertCommand(before: '', after: '', placeholder: '正文'),
      ),
      af.ParagraphBlockKeys.type,
    );
  });

  test('editor source mode is kept in the more menu bottom sheet', () {
    final source = File('lib/main.dart').readAsStringSync();
    final editorView = RegExp(
      r'class _EditorView[\s\S]*?enum _EditorMenuAction',
    ).firstMatch(source)!.group(0)!;
    final moreMenu = RegExp(
      r'class _EditorMoreMenu[\s\S]*?class _PendingAiReviewBanner',
    ).firstMatch(source)!.group(0)!;

    expect(editorView, isNot(contains('SegmentedButton<bool>')));
    expect(editorView, contains('_EditorMoreMenu('));
    expect(editorView, contains('_showSourceMarkdownSheet(context)'));
    expect(editorView, contains('showModalBottomSheet<void>'));
    expect(editorView, contains('Markdown 源码'));
    expect(editorView, contains('源码已复制'));
    expect(editorView, contains('源码改动会立即同步到当前编辑器'));
    expect(moreMenu, contains('查看/编辑源码'));
    expect(moreMenu, contains('复制 Markdown'));
    expect(moreMenu, contains('分享'));
    expect(moreMenu, contains('识别全部图片'));
    expect(moreMenu, contains('noteLocationActionLabel'));
    expect(moreMenu, contains('BoxConstraints(minWidth: 220'));
    expect(moreMenu, isNot(contains('BoxConstraints.tightFor')));
  });

  test('more and context menus never render empty popovers', () {
    final source = File('lib/main.dart').readAsStringSync();
    final moreMenu = RegExp(
      r'class _EditorMoreMenu[\s\S]*?class _PendingAiReviewBanner',
    ).firstMatch(source)!.group(0)!;
    final imageSurface = RegExp(
      r'class _MarkdownImageActionSurface[\s\S]*?class _ImageActionMenuRow',
    ).firstMatch(source)!.group(0)!;
    final inboxSurface = RegExp(
      r'class _InboxActionSurface[\s\S]*?class _SwipeActionBackground',
    ).firstMatch(source)!.group(0)!;

    expect(RegExp('PopupMenuItem').allMatches(moreMenu).length, greaterThan(4));
    expect(moreMenu, contains('查看/编辑源码'));
    expect(moreMenu, contains('复制 Markdown'));
    expect(moreMenu, contains('识别全部图片'));
    expect(moreMenu, contains('BoxConstraints(minWidth: 220'));
    expect(moreMenu, isNot(contains('BoxConstraints.tightFor')));
    expect(imageSurface, contains('放大查看'));
    expect(imageSurface, contains('复制图片链接'));
    expect(imageSurface, contains('识别文字'));
    expect(
      inboxSurface,
      contains('for (final action in inboxNoteMenuActions)'),
    );
    expect(inboxNoteMenuActions, isNotEmpty);
    expect(inboxNoteMenuActions.length, greaterThan(3));
  });

  test('editor toolbar keeps metadata above icon-only formatting tools', () {
    final source = File('lib/main.dart').readAsStringSync();
    final editorView = RegExp(
      r'class _EditorView[\s\S]*?enum _EditorMenuAction',
    ).firstMatch(source)!.group(0)!;
    final toolbar = RegExp(
      r'class _MarkdownToolbar[\s\S]*?class _ApiStudioView',
    ).firstMatch(source)!.group(0)!;

    expect(
      editorView.indexOf('_CompactNoteMetadataBar'),
      lessThan(editorView.indexOf('_MarkdownToolbar(')),
    );
    expect(toolbar, contains("label: '这是标题'"));
    expect(toolbar, contains("label: '这是正文'"));
    expect(toolbar, contains('SizedBox.square'));
    expect(toolbar, contains('hoverColor'));
    expect(toolbar, isNot(contains('OutlinedButton.icon')));
    expect(source, contains('bool isParagraphToolbarCommand'));
    expect(source, contains('af.ParagraphBlockKeys.type'));
  });

  test('write confirmation page supports full text review actions', () {
    final source = File('lib/main.dart').readAsStringSync();
    final previewPanel = RegExp(
      r'class _AiConfirmPreviewPanel[\s\S]*?class _PlatformBadgeRow',
    ).firstMatch(source)!.group(0)!;

    expect(source, contains('Dialog.fullscreen'));
    expect(source, contains('_AiConfirmMetadataPanel'));
    expect(source, contains('_AiConfirmPreviewPanel'));
    expect(previewPanel, contains('读取到的完整正文'));
    expect(previewPanel, contains('搜索正文'));
    expect(previewPanel, contains('只看匹配段落'));
    expect(previewPanel, contains('复制正文'));
    expect(previewPanel, contains('countTextMatches'));
    expect(previewPanel, contains('markdownBlocksMatchingQuery'));
    expect(previewPanel, contains('SelectableText'));
    expect(previewPanel, contains('Markdown('));
    expect(previewPanel, isNot(contains('完整读取文字可在此滚动查看')));
  });

  test('frontmatter toolbar command inserts editable metadata template', () {
    final value = applyMarkdownInsertCommand(
      const TextEditingValue(
        text: '# 正文\n\n内容',
        selection: TextSelection.collapsed(offset: 0),
      ),
      frontmatterInsertCommand(),
    );

    expect(value.text, startsWith('---\ntitle: 标题\nsource_url: ""'));
    expect(value.text, contains('source_platform: "manual"'));
    expect(value.text, contains('attachment_details: []'));
    expect(value.text, contains('---\n\n# 正文'));
    expect(value.selection.start, '---\ntitle: '.length);
    expect(value.selection.end, '---\ntitle: 标题'.length);
  });

  test(
    'drawerSwipeShouldOpen opens compact side menu with right swipe only',
    () {
      expect(
        drawerSwipeShouldOpen(
          screenWidth: 720,
          start: const Offset(24, 300),
          current: const Offset(180, 320),
          drawerOpen: false,
        ),
        isTrue,
      );
      expect(
        drawerSwipeShouldOpen(
          screenWidth: 720,
          start: const Offset(320, 300),
          current: const Offset(520, 305),
          drawerOpen: false,
        ),
        isFalse,
      );
      expect(
        drawerSwipeShouldOpen(
          screenWidth: 720,
          start: const Offset(48, 300),
          current: const Offset(220, 305),
          drawerOpen: false,
        ),
        isFalse,
      );
      expect(
        drawerSwipeShouldOpen(
          screenWidth: 720,
          start: const Offset(24, 300),
          current: const Offset(190, 460),
          drawerOpen: false,
        ),
        isFalse,
      );
      expect(
        drawerSwipeShouldOpen(
          screenWidth: 1100,
          start: const Offset(24, 300),
          current: const Offset(190, 305),
          drawerOpen: false,
        ),
        isFalse,
      );
      expect(
        drawerSwipeShouldOpen(
          screenWidth: 720,
          start: const Offset(24, 300),
          current: const Offset(190, 305),
          drawerOpen: true,
        ),
        isFalse,
      );
    },
  );

  test('applyMarkdownInsertCommand places cursor inside empty formatting', () {
    final value = applyMarkdownInsertCommand(
      const TextEditingValue(
        text: 'hello',
        selection: TextSelection.collapsed(offset: 5),
      ),
      const MarkdownInsertCommand(
        before: '**',
        after: '**',
        selectionStartOffset: 2,
      ),
    );

    expect(value.text, 'hello****');
    expect(value.selection.baseOffset, 7);
    expect(value.selection.extentOffset, 7);
  });

  test('applyMarkdownInsertCommand wraps selected text', () {
    final value = applyMarkdownInsertCommand(
      const TextEditingValue(
        text: '写一段正文',
        selection: TextSelection(baseOffset: 1, extentOffset: 3),
      ),
      const MarkdownInsertCommand(
        before: '**',
        after: '**',
        selectionStartOffset: 2,
      ),
    );

    expect(value.text, '写**一段**正文');
    expect(value.selection.baseOffset, 7);
  });

  test('applyMarkdownInsertCommand can select inserted placeholders', () {
    final value = applyMarkdownInsertCommand(
      const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      ),
      const MarkdownInsertCommand(
        before: '[',
        after: '](https://)',
        placeholder: '文字',
        selectionStartOffset: 1,
        selectionEndOffset: 3,
      ),
    );

    expect(value.text, '[文字](https://)');
    expect(value.selection.baseOffset, 1);
    expect(value.selection.extentOffset, 3);
  });

  test('applyInlineMarkdownCommand updates block text and notifies parent', () {
    final controller = TextEditingController(text: '把这段文字加粗');
    addTearDown(controller.dispose);
    controller.selection = const TextSelection(baseOffset: 1, extentOffset: 5);
    var emitted = '';

    applyInlineMarkdownCommand(
      controller: controller,
      command: const MarkdownInsertCommand(
        before: '**',
        after: '**',
        selectionStartOffset: 2,
      ),
      onChanged: (value) => emitted = value,
    );

    expect(controller.text, '把**这段文字**加粗');
    expect(emitted, controller.text);
  });

  test('buildMarkdownInlineTextSpan styles common inline markdown', () {
    final span = buildMarkdownInlineTextSpan(
      '这是 **粗体** 和 *斜体*、`代码`、[链接](https://example.com)',
      const TextStyle(color: Color(0xFF111111)),
    );
    final children = span.children!.whereType<TextSpan>().toList();

    expect(children.any((child) => child.text == '粗体'), isTrue);
    expect(
      children.firstWhere((child) => child.text == '粗体').style?.fontWeight,
      FontWeight.w900,
    );
    expect(
      children.firstWhere((child) => child.text == '斜体').style?.fontStyle,
      FontStyle.italic,
    );
    expect(
      children.firstWhere((child) => child.text == '代码').style?.fontFamily,
      'Menlo',
    );
    expect(
      children.firstWhere((child) => child.text == '链接').style?.decoration,
      TextDecoration.underline,
    );
  });

  test('importedAttachmentVaultFolder routes files by content type', () {
    expect(importedAttachmentVaultFolder('/tmp/photo.HEIC'), 'Images');
    expect(importedAttachmentVaultFolder('/tmp/voice.m4a'), 'Audio');
    expect(importedAttachmentVaultFolder('/tmp/movie.webm'), 'Video');
    expect(importedAttachmentVaultFolder('/tmp/report.pdf'), 'PDFs');
    expect(importedAttachmentVaultFolder('/tmp/sheet.xlsx'), 'Documents');
    expect(importedAttachmentVaultFolder('/tmp/archive.zip'), 'Attachments');
  });

  test('vaultRelativeAttachmentLink keeps Markdown portable inside Vault', () {
    expect(
      vaultRelativeAttachmentLink(
        rootPath: '/vault',
        filePath: '/vault/Images/cover photo #1?.jpg',
      ),
      'Images/cover%20photo%20%231%3F.jpg',
    );
    expect(
      vaultRelativeAttachmentLink(
        rootPath: '/vault',
        filePath: '/vault/Documents/中文 文件.pdf',
      ),
      'Documents/%E4%B8%AD%E6%96%87%20%E6%96%87%E4%BB%B6.pdf',
    );
    expect(
      vaultRelativeAttachmentLink(rootPath: '/vault', filePath: '/tmp/a.jpg'),
      '/tmp/a.jpg',
    );
    expect(markdownLinkPath('Images/a b/c#d.png'), 'Images/a%20b/c%23d.png');
    expect(isRemoteAttachmentLink('https://cdn.example.com/a.jpg'), isTrue);
    expect(isRemoteAttachmentLink('Images/a.jpg'), isFalse);
  });

  test('image OCR helpers extract images and append OCR sections', () {
    final markdown = '''
---
attachments: ["Images/a.jpg", "Documents/a.pdf"]
---

# Note

![](https://cdn.example.com/b.png)
''';
    final images = imageAttachmentsFromMarkdown(markdown);
    final updated = appendImageOcrResults(
      markdown: markdown,
      results: const [
        ImageOcrResult(imageUrl: 'Images/a.jpg', title: '封面', text: '图片里的文字'),
        ImageOcrResult(
          imageUrl: 'https://cdn.example.com/b.png',
          text: '远程图片文字',
        ),
      ],
    );

    expect(images, ['Images/a.jpg', 'https://cdn.example.com/b.png']);
    expect(updated, contains('## 图片 OCR'));
    expect(updated, contains('### 封面'));
    expect(updated, contains('[图片链接](Images/a.jpg)'));
    expect(updated, contains('图片里的文字'));
    expect(updated, contains('远程图片文字'));
  });

  test('media transcription helpers append audio and video sections', () {
    final updated = appendMediaTranscriptionResults(
      markdown: '# Note\n\n正文',
      results: const [
        MediaTranscriptionResult(
          mediaUrl: 'https://cdn.example.com/voice.m4a',
          inputKind: 'audio',
          title: '访谈录音',
          text: '这是一段录音逐字稿',
        ),
        MediaTranscriptionResult(
          mediaUrl: 'https://cdn.example.com/video.mp4',
          inputKind: 'video',
          text: '这是一段视频转写',
        ),
      ],
    );

    expect(updated, contains('## 音频转写'));
    expect(updated, contains('### 访谈录音'));
    expect(updated, contains('[音频链接](https://cdn.example.com/voice.m4a)'));
    expect(updated, contains('这是一段录音逐字稿'));
    expect(updated, contains('## 视频转写'));
    expect(updated, contains('[视频链接](https://cdn.example.com/video.mp4)'));
    expect(updated, contains('这是一段视频转写'));
  });

  test('captured media text policy helpers keep settings readable', () {
    expect(
      capturedMediaTextPolicyFromStorage('ask'),
      CapturedMediaTextPolicy.ask,
    );
    expect(
      capturedMediaTextPolicyFromStorage('linksOnly'),
      CapturedMediaTextPolicy.linksOnly,
    );
    expect(
      capturedMediaTextPolicyFromStorage(null),
      CapturedMediaTextPolicy.auto,
    );
    expect(capturedMediaTextPolicyLabel(CapturedMediaTextPolicy.ask), '每次询问');
    expect(
      capturedMediaTextPolicyDescription(CapturedMediaTextPolicy.linksOnly),
      contains('只保存附件链接'),
    );
  });

  test(
    'extractMarkdownLinkTargets keeps parenthesized attachment paths intact',
    () {
      final targets = extractMarkdownLinkTargets('''
![](Images/photo%20(1).jpg)
- [PDF](Documents/report%20(最终).pdf)
- [Video](https://cdn.example.com/video(clip).mp4)
''');

      expect(targets, [
        'Images/photo%20(1).jpg',
        'Documents/report%20(最终).pdf',
        'https://cdn.example.com/video(clip).mp4',
      ]);
    },
  );

  test('markdownAttachmentLink keeps targets but shortens visible labels', () {
    expect(
      attachmentDisplayLabel('Images/%E4%B8%AD%E6%96%87%20(1).jpg'),
      '中文 (1).jpg',
    );
    expect(
      markdownAttachmentLink('https://cdn.example.com/path/video.mp4?token=1'),
      '- [video.mp4](https://cdn.example.com/path/video.mp4?token=1)',
    );
    expect(
      markdownAttachmentLink('Documents/report[final].pdf'),
      r'- [report\[final\].pdf](Documents/report[final].pdf)',
    );
  });

  test('attachment detail metadata classifies media and storage', () {
    expect(attachmentKind('Images/a.heic'), 'image');
    expect(attachmentKind('https://cdn.example.com/v.m3u8'), 'video');
    expect(attachmentKind('Audio/voice.m4a'), 'audio');
    expect(attachmentKind('PDFs/report.pdf'), 'pdf');
    expect(attachmentKind('Documents/note.docx'), 'document');
    expect(attachmentKind('Documents/sheet.xlsx'), 'spreadsheet');

    final yaml = attachmentsDetailsYaml([
      'Images/local.jpg',
      'https://cdn.example.com/voice.mp3',
    ]);

    expect(yaml, contains('name: "local.jpg"'));
    expect(yaml, contains('type: "image"'));
    expect(yaml, contains('storage: "local"'));
    expect(yaml, contains('type: "audio"'));
    expect(yaml, contains('storage: "remote"'));
  });

  test('generated markdown records every required media attachment type', () {
    final markdown = buildMdAllMarkdown(
      title: '附件覆盖',
      sourceUrl: 'mdall://test/attachments',
      platform: 'test',
      contentType: 'mixed_import',
      author: '',
      content: '附件均需进入 Frontmatter 和正文附件区。',
      summary: '测试附件模型。',
      tags: const ['附件'],
      attachments: const [
        'https://cdn.example.com/photo.jpg',
        'https://cdn.example.com/audio.m4a',
        'https://cdn.example.com/video.mp4',
        'https://cdn.example.com/report.pdf',
        'https://cdn.example.com/doc.docx',
        'https://cdn.example.com/sheet.xlsx',
      ],
    );

    final frontmatter = loadYaml(markdown.split('---')[1]) as YamlMap;
    final details = frontmatter['attachment_details'] as YamlList;

    expect(frontmatter['attachments'], hasLength(6));
    expect(details.map((item) => item['type']).toSet(), {
      'image',
      'audio',
      'video',
      'pdf',
      'document',
      'spreadsheet',
    });
    expect(details.every((item) => item['storage'] == 'remote'), isTrue);
    expect(markdown, contains('![](https://cdn.example.com/photo.jpg)'));
    expect(
      markdown,
      contains('- [audio.m4a](https://cdn.example.com/audio.m4a)'),
    );
    expect(
      markdown,
      contains('- [video.mp4](https://cdn.example.com/video.mp4)'),
    );
    expect(
      markdown,
      contains('- [report.pdf](https://cdn.example.com/report.pdf)'),
    );
    expect(
      markdown,
      contains('- [doc.docx](https://cdn.example.com/doc.docx)'),
    );
    expect(
      markdown,
      contains('- [sheet.xlsx](https://cdn.example.com/sheet.xlsx)'),
    );
  });

  test('remoteAttachmentFileName keeps useful extension information', () {
    final fromPath = remoteAttachmentFileName(
      Uri.parse('https://cdn.example.com/images/cover photo.webp?token=1'),
      null,
    );
    final fromType = remoteAttachmentFileName(
      Uri.parse('https://cdn.example.com/download?id=1'),
      'image/png; charset=binary',
    );

    expect(fromPath, endsWith('-cover%20photo.webp'));
    expect(fromPath, isNot(contains('?token')));
    expect(fromType, endsWith('-remote-attachment.png'));
  });

  test('data URI attachments decode into safe attachment files', () {
    final decoded = decodeDataUriAttachment(
      'data:image/png;base64,iVBORw0KGgo=',
    );
    final text = decodeDataUriAttachment('data:text/plain,hello%20mdAll');

    expect(decoded, isNotNull);
    expect(decoded!.contentType, 'image/png');
    expect(decoded.bytes, isNotEmpty);
    expect(text, isNotNull);
    expect(utf8.decode(text!.bytes), 'hello mdAll');
    expect(
      dataUriAttachmentFileName('image/png', now: DateTime(2026, 1, 2, 3, 4)),
      '20260102-030400-inline-attachment.png',
    );
    expect(decodeDataUriAttachment('https://example.com/a.png'), isNull);
  });

  test('imported file content respects extraction preference', () {
    expect(importedFilesNoteTitle(['/tmp/会议录音.m4a']), '会议录音');
    expect(
      importedFilesNoteTitle([
        '/tmp/a.jpg',
        '/tmp/b.heic',
        '/tmp/report.pdf',
        '/tmp/sheet.xlsx',
      ]),
      '4 个文件：图片 2、PDF 1、表格 1',
    );
    expect(
      importedFilesMarkdownContent(
        extractedSections: const ['## a.txt\n\n正文'],
        autoExtractText: true,
      ),
      contains('## a.txt'),
    );
    expect(
      importedFilesMarkdownContent(
        extractedSections: const ['## a.txt\n\n正文'],
        autoExtractText: false,
      ),
      isNot(contains('## a.txt')),
    );
    expect(
      importedFilesSummaryFallback(
        attachmentCount: 2,
        extractedCount: 1,
        autoExtractText: true,
      ),
      '已导入 2 个附件，其中 1 个已抽取为 Markdown 正文。',
    );
    expect(
      importedFilesSummaryFallback(
        attachmentCount: 2,
        extractedCount: 0,
        autoExtractText: true,
      ),
      '已导入 2 个附件，正文抽取待工作流处理。',
    );
    expect(
      importedFilesSummaryFallback(
        attachmentCount: 2,
        extractedCount: 0,
        autoExtractText: false,
      ),
      '已导入 2 个附件，并按设置跳过正文抽取。',
    );
    expect(
      importedFilesResultNotice(
        attachmentCount: 3,
        extractedCount: 2,
        skippedCount: 1,
        autoExtractText: true,
      ),
      '已导入 3 个文件，抽取正文 2 个，跳过 1 个不可读取项目',
    );
    expect(
      importedFilesResultNotice(
        attachmentCount: 2,
        extractedCount: 0,
        skippedCount: 0,
        autoExtractText: false,
      ),
      '已导入 2 个文件，仅保留附件链接',
    );
    expect(
      importedFilesResultNotice(
        attachmentCount: 0,
        extractedCount: 0,
        skippedCount: 2,
        autoExtractText: true,
      ),
      '没有可导入的文件，已跳过 2 个不可读取项目',
    );
  });

  test('webClipContentFromHtml extracts title body and cover image', () {
    final clip = webClipContentFromHtml(
      url: 'https://example.com/articles/1',
      html: '''
<html>
  <head>
    <title>Fallback</title>
    <meta property="og:title" content="网页标题 &amp; mdAll">
    <meta property="og:image" content="/cover.jpg">
    <style>.hidden{display:none}</style>
  </head>
  <body>
    <h1>标题</h1>
    <p>第一段 &amp; 第二段</p>
    <script>bad()</script>
  </body>
</html>
''',
    );

    expect(clip.title, '网页标题 & mdAll');
    expect(clip.content, contains('第一段 & 第二段'));
    expect(clip.content, isNot(contains('bad()')));
    expect(clip.attachments, ['https://example.com/cover.jpg']);
  });

  test(
    'writeMarkdownShareFile writes current markdown to a .md file',
    () async {
      final dir = await Directory.systemTemp.createTemp('mdall-share-');
      addTearDown(() => dir.delete(recursive: true));

      final file = await writeMarkdownShareFile(
        directory: dir,
        title: '分享:测试/笔记',
        markdown: '# 当前编辑内容\n\n这是未保存但要分享的内容。',
      );

      expect(file.path, endsWith('当前编辑内容.md'));
      expect(await file.readAsString(), contains('未保存但要分享'));

      final second = await writeMarkdownShareFile(
        directory: dir,
        title: '分享:测试/笔记',
        markdown: '# 当前编辑内容\n\n第二次分享不覆盖第一次。',
      );
      expect(second.path, endsWith('当前编辑内容-2.md'));
      expect(await file.readAsString(), contains('未保存但要分享'));
      expect(await second.readAsString(), contains('第二次分享'));
    },
  );

  test('uniqueFileCandidate appends suffixes instead of overwriting', () async {
    final dir = await Directory.systemTemp.createTemp('mdall-unique-file-');
    addTearDown(() => dir.delete(recursive: true));
    final existing = File('${dir.path}/asset.txt');
    await existing.writeAsString('one');
    await File('${dir.path}/asset-2.txt').writeAsString('two');

    expect(uniqueFileCandidate(existing).path, endsWith('asset-3.txt'));

    final noExtension = File('${dir.path}/README');
    await noExtension.writeAsString('readme');
    expect(uniqueFileCandidate(noExtension).path, endsWith('README-2'));
  });

  test(
    'archiveOrTrashNoteTarget keeps note moves inside Vault folders',
    () async {
      final dir = await Directory.systemTemp.createTemp('mdall-note-actions-');
      addTearDown(() => dir.delete(recursive: true));
      final source = File(p.join(dir.path, 'Inbox', 'note.md'));
      await source.parent.create(recursive: true);
      await source.writeAsString('# Note');
      await File(
        p.join(dir.path, 'Archive', 'note.md'),
      ).create(recursive: true);

      final archive = archiveOrTrashNoteTarget(
        root: dir,
        source: source,
        folder: 'Archive',
      );
      final trash = archiveOrTrashNoteTarget(
        root: dir,
        source: source,
        folder: 'Trash',
      );

      expect(archive.path, endsWith(p.join('Archive', 'note-2.md')));
      expect(trash.path, endsWith(p.join('Trash', 'note.md')));
    },
  );

  test('inbox note action labels cover desktop and mobile menus', () {
    expect(inboxNoteMenuActions, contains(InboxNoteAction.copyMarkdown));
    expect(inboxNoteMenuActions.first, InboxNoteAction.multiSelect);
    expect(inboxNoteMenuActions, contains(InboxNoteAction.archive));
    expect(inboxNoteMenuActions, contains(InboxNoteAction.delete));
    expect(inboxNoteActionLabel(InboxNoteAction.copyMarkdown), '复制 Markdown');
    expect(inboxNoteActionLabel(InboxNoteAction.copySource), '复制来源链接');
    expect(inboxNoteActionLabel(InboxNoteAction.share), '分享');
    expect(inboxNoteActionLabel(InboxNoteAction.multiSelect), '多选');
    expect(inboxNoteActionIcon(InboxNoteAction.delete), Symbols.delete);
  });

  test('inbox multi-selection supports replace toggle and range selection', () {
    CaptureItem item(String path) => CaptureItem(
      id: path,
      title: p.basenameWithoutExtension(path),
      source: 'manual',
      summary: 'summary',
      markdown: '# Note',
      tags: const [],
      attachments: const [],
      path: path,
      createdAt: DateTime(2026, 1, 1),
    );

    final items = [
      item('/vault/a.md'),
      item('/vault/b.md'),
      item('/vault/c.md'),
      item('/vault/d.md'),
    ];

    expect(
      updateInboxSelection(
        items: items,
        currentPaths: const {},
        clicked: items[1],
        anchorPath: null,
        intent: InboxSelectionIntent.replace,
      ),
      {'/vault/b.md'},
    );
    expect(
      updateInboxSelection(
        items: items,
        currentPaths: {'/vault/b.md'},
        clicked: items[2],
        anchorPath: '/vault/b.md',
        intent: InboxSelectionIntent.toggle,
      ),
      {'/vault/b.md', '/vault/c.md'},
    );
    expect(
      updateInboxSelection(
        items: items,
        currentPaths: {'/vault/b.md'},
        clicked: items[3],
        anchorPath: '/vault/b.md',
        intent: InboxSelectionIntent.extend,
      ),
      {'/vault/b.md', '/vault/c.md', '/vault/d.md'},
    );
    expect(
      selectedItemsFromPaths(items, {
        '/vault/d.md',
        '/vault/a.md',
      }).map((item) => item.path),
      ['/vault/a.md', '/vault/d.md'],
    );
  });

  test('inbox selection intent follows desktop modifier keys', () {
    expect(
      inboxSelectionIntentFromPressedKeys({LogicalKeyboardKey.shiftLeft}),
      InboxSelectionIntent.extend,
    );
    expect(
      inboxSelectionIntentFromPressedKeys({LogicalKeyboardKey.metaLeft}),
      InboxSelectionIntent.toggle,
    );
    expect(
      inboxSelectionIntentFromPressedKeys({LogicalKeyboardKey.controlRight}),
      InboxSelectionIntent.toggle,
    );
    expect(
      inboxSelectionIntentFromPressedKeys(const {}),
      InboxSelectionIntent.replace,
    );
  });

  test('extractMarkdownFromLocalFile reads text files', () async {
    final dir = await Directory.systemTemp.createTemp('mdall-test-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/note.txt');
    await file.writeAsString('第一行\n第二行');

    final extracted = await extractMarkdownFromLocalFile(file);

    expect(extracted.markdownSection, contains('## note.txt'));
    expect(extracted.markdownSection, contains('第一行'));
    expect(extracted.tags, contains('文本'));
  });

  test('extractMarkdownFromLocalFile converts csv to markdown table', () async {
    final dir = await Directory.systemTemp.createTemp('mdall-test-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/sheet.csv');
    await file.writeAsString('标题,数量\n苹果,3\n梨,5');

    final extracted = await extractMarkdownFromLocalFile(file);

    expect(extracted.markdownSection, contains('| 标题 | 数量 |'));
    expect(extracted.markdownSection, contains('| 苹果 | 3 |'));
    expect(extracted.tags, contains('表格'));
  });

  test('extractMarkdownFromLocalFile strips html chrome', () async {
    final dir = await Directory.systemTemp.createTemp('mdall-test-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/page.html');
    await file.writeAsString(
      '<html><style>.x{}</style><body><h1>标题</h1><p>正文 &amp; 更多</p></body></html>',
    );

    final extracted = await extractMarkdownFromLocalFile(file);

    expect(extracted.markdownSection, contains('标题'));
    expect(extracted.markdownSection, contains('正文 & 更多'));
    expect(extracted.markdownSection, isNot(contains('<style>')));
    expect(extracted.tags, contains('网页'));
  });

  test('extractMarkdownFromLocalFile reads docx document text', () async {
    final dir = await Directory.systemTemp.createTemp('mdall-docx-');
    addTearDown(() => dir.delete(recursive: true));
    final archive = Archive()
      ..addFile(
        ArchiveFile.string('word/document.xml', '''
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    <w:p><w:r><w:t>第一段 Word 内容</w:t></w:r></w:p>
    <w:p><w:r><w:t>第二段</w:t></w:r></w:p>
  </w:body>
</w:document>
'''),
      );
    final file = File('${dir.path}/note.docx');
    await file.writeAsBytes(ZipEncoder().encode(archive));

    final extracted = await extractMarkdownFromLocalFile(file);

    expect(extracted.markdownSection, contains('第一段 Word 内容'));
    expect(extracted.markdownSection, contains('第二段'));
    expect(extracted.tags, contains('Word'));
  });

  test(
    'extractMarkdownFromLocalFile reads xlsx shared and inline strings',
    () async {
      final dir = await Directory.systemTemp.createTemp('mdall-xlsx-');
      addTearDown(() => dir.delete(recursive: true));
      final archive = Archive()
        ..addFile(
          ArchiveFile.string('xl/sharedStrings.xml', '''
<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <si><t>标题</t></si>
  <si><t>数量</t></si>
  <si><t>苹果</t></si>
</sst>
'''),
        )
        ..addFile(
          ArchiveFile.string('xl/worksheets/sheet1.xml', '''
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
  <sheetData>
    <row r="1">
      <c r="A1" t="s"><v>0</v></c>
      <c r="B1" t="s"><v>1</v></c>
    </row>
    <row r="2">
      <c r="A2" t="s"><v>2</v></c>
      <c r="B2"><v>3</v></c>
    </row>
    <row r="3">
      <c r="A3" t="inlineStr"><is><t>梨</t></is></c>
      <c r="B3" t="b"><v>1</v></c>
    </row>
  </sheetData>
</worksheet>
'''),
        );
      final file = File('${dir.path}/sheet.xlsx');
      await file.writeAsBytes(ZipEncoder().encode(archive));

      final extracted = await extractMarkdownFromLocalFile(file);

      expect(extracted.markdownSection, contains('| 标题 | 数量 |'));
      expect(extracted.markdownSection, contains('| 苹果 | 3 |'));
      expect(extracted.markdownSection, contains('| 梨 | TRUE |'));
      expect(extracted.tags, contains('Excel'));
    },
  );

  test(
    'extractMarkdownFromLocalFile marks media as pending workflow work',
    () async {
      final dir = await Directory.systemTemp.createTemp('mdall-media-');
      addTearDown(() => dir.delete(recursive: true));
      final image = File('${dir.path}/photo.jpg')..writeAsBytesSync([1, 2, 3]);
      final audio = File('${dir.path}/voice.m4a')..writeAsBytesSync([1, 2, 3]);
      final video = File('${dir.path}/clip.mp4')..writeAsBytesSync([1, 2, 3]);

      final imageExtracted = await extractMarkdownFromLocalFile(image);
      final audioExtracted = await extractMarkdownFromLocalFile(audio);
      final videoExtracted = await extractMarkdownFromLocalFile(video);

      expect(imageExtracted.markdownSection, contains('OCR 工作流'));
      expect(imageExtracted.tags, containsAll(['图片', 'OCR', '待处理']));
      expect(audioExtracted.markdownSection, contains('语音转文字工作流'));
      expect(audioExtracted.tags, containsAll(['音频', '转写', '待处理']));
      expect(videoExtracted.markdownSection, contains('视频转文字工作流'));
      expect(videoExtracted.tags, containsAll(['视频', '转写', '待处理']));
    },
  );

  test('markdownPreviewBody hides YAML frontmatter', () {
    final preview = markdownPreviewBody('''---
title: "Demo"
tags: ["剪藏"]
---

# Demo

正文
''');

    expect(preview, startsWith('# Demo'));
    expect(preview, isNot(contains('title: "Demo"')));
  });

  test('replaceMarkdownBody preserves frontmatter for visual editing', () {
    final updated = replaceMarkdownBody('''---
title: "Demo"
summary: "旧摘要"
---

# Demo

旧正文
''', '# Demo\n\n新正文');

    expect(updated, contains('title: "Demo"'));
    expect(updated, contains('summary: "旧摘要"'));
    expect(markdownPreviewBody(updated), '# Demo\n\n新正文');
  });

  test('parseMarkdownVisualBlocks recognizes editable markdown blocks', () {
    const markdown = '''
# 标题

第一段文字

- 项目一
- 项目二

> 引用

```dart
void main() {}
```

| A | B |
| - | - |
| 1 | 2 |

![图](https://cdn.example.com/a.jpg)

---
''';
    final blocks = parseMarkdownVisualBlocks(markdown);

    expect(blocks.map((block) => block.kind), [
      MarkdownVisualBlockKind.heading,
      MarkdownVisualBlockKind.paragraph,
      MarkdownVisualBlockKind.list,
      MarkdownVisualBlockKind.quote,
      MarkdownVisualBlockKind.code,
      MarkdownVisualBlockKind.table,
      MarkdownVisualBlockKind.image,
      MarkdownVisualBlockKind.horizontalRule,
    ]);
    expect(blocks.first.headingLevel, 1);
    expect(blocks[2].markdown, contains('项目二'));
    expect(blocks[4].markdown, contains('void main'));
    expect(blocks.last.kind, MarkdownVisualBlockKind.horizontalRule);
    expect(blocks[6].start, greaterThan(blocks.first.start));
    expect(
      firstMarkdownImageUrl(blocks[6].markdown),
      'https://cdn.example.com/a.jpg',
    );
    expect(markdownImageAltText(blocks[6].markdown), '图');
  });

  test(
    'visual editor keeps paragraphs non-monospace and divider blocks visual',
    () {
      final paragraphStyle = genericEditorTextStyle(
        MarkdownVisualBlockKind.paragraph,
      );
      final codeStyle = genericEditorTextStyle(MarkdownVisualBlockKind.code);

      expect(paragraphStyle.fontFamily, isNull);
      expect(paragraphStyle.fontSize, 15);
      expect(codeStyle.fontFamily, 'Menlo');
      expect(
        markdownVisualBlockKindForLine('---'),
        MarkdownVisualBlockKind.horizontalRule,
      );
    },
  );

  test('markdown heading helpers support visual level editing', () {
    final heading = parseMarkdownHeading('###   视觉标题   ')!;

    expect(heading.level, 3);
    expect(heading.text, '视觉标题');
    expect(
      MarkdownHeadingModel(level: 2, text: heading.text).toMarkdown(),
      '## 视觉标题',
    );
    expect(
      MarkdownHeadingModel(level: 8, text: '超限').toMarkdown(),
      '###### 超限',
    );
    expect(MarkdownHeadingModel(level: 1, text: '   ').toMarkdown(), '# 标题');
    expect(parseMarkdownHeading('普通段落'), isNull);
  });

  test('markdown quote helpers support visual quote editing', () {
    final quote = parseMarkdownQuote('> 第一行\n> **第二行**')!;

    expect(quote.text, '第一行\n**第二行**');
    expect(
      MarkdownQuoteModel(text: quote.text).toMarkdown(),
      '> 第一行\n> **第二行**',
    );
    expect(MarkdownQuoteModel(text: '   ').toMarkdown(), '> 引用');
    expect(parseMarkdownQuote('普通段落'), isNull);
  });

  test('markdown code block helpers support visual code editing', () {
    final code = parseMarkdownCodeBlock('''```dart
void main() {
  print("hi");
}
```''')!;

    expect(code.language, 'dart');
    expect(code.code, contains('print("hi")'));
    expect(
      MarkdownCodeBlockModel(
        language: ' ts ',
        code: 'const a = 1;\n',
      ).toMarkdown(),
      '```ts\nconst a = 1;\n```',
    );
    expect(parseMarkdownCodeBlock('`inline`'), isNull);
  });

  test('markdown list helpers support visual list editing', () {
    final bullet = parseMarkdownList('- 苹果\n* 梨')!;
    final numbered = parseMarkdownList('1. 第一步\n2. 第二步')!;

    expect(bullet.ordered, isFalse);
    expect(bullet.items, ['苹果', '梨']);
    expect(numbered.ordered, isTrue);
    expect(numbered.items, ['第一步', '第二步']);
    expect(
      MarkdownListModel(ordered: true, items: ['先做', '再做']).toMarkdown(),
      '1. 先做\n2. 再做',
    );
    expect(
      MarkdownListModel(ordered: false, items: ['  ']).toMarkdown(),
      '- 列表项',
    );
    expect(parseMarkdownList('- [ ] 待办'), isNull);
    expect(parseMarkdownList('- 项目\n1. 混合'), isNull);
  });

  test('markdown image helpers support visual image editing', () {
    final image = parseMarkdownImage(r'![封面\]图](Images/a.jpg "title")')!;

    expect(image.alt, '封面]图');
    expect(image.url, 'Images/a.jpg');
    expect(firstMarkdownImageUrl(image.toMarkdown()), 'Images/a.jpg');
    expect(markdownImageAltText(image.toMarkdown()), '封面]图');
    expect(
      MarkdownImageModel(
        alt: '新]图',
        url: 'https://cdn.example.com/a.jpg',
      ).toMarkdown(),
      r'![新\]图](https://cdn.example.com/a.jpg)',
    );
    expect(parseMarkdownImage('[普通链接](https://example.com)'), isNull);
  });

  test('markdown table helpers support cell-level editing round trip', () {
    const markdown = '''
| 标题 | 说明 |
| --- | --- |
| 苹果 | 甜\\|脆 |
| 梨 | 5 |
''';
    final table = parseMarkdownTable(markdown)!;

    expect(table.columnCount, 2);
    expect(table.rows[0], ['标题', '说明']);
    expect(table.rows[1], ['苹果', '甜|脆']);

    final edited = MarkdownTableModel(
      rows: [
        table.rows[0],
        ['苹果', '更甜'],
        table.rows[2],
      ],
    );
    final output = markdownTableToMarkdown(edited);

    expect(output, contains('| 苹果 | 更甜 |'));
    expect(output, contains('| --- | --- |'));
    expect(markdownTableToMarkdown(table), contains(r'甜\|脆'));

    final withRow = markdownTableAddRow(table);
    final withColumn = markdownTableAddColumn(table);
    final rowRemoved = markdownTableRemoveLastRow(withRow);
    final columnRemoved = markdownTableRemoveLastColumn(withColumn);

    expect(withRow.rows.length, table.rows.length + 1);
    expect(withColumn.columnCount, table.columnCount + 1);
    expect(withColumn.rows.first.last, '列 3');
    expect(markdownTableToMarkdown(withColumn), contains('| 标题 | 说明 | 列 3 |'));
    expect(rowRemoved.rows.length, table.rows.length);
    expect(columnRemoved.columnCount, table.columnCount);
  });

  test('markdown task list helpers support visual checkbox toggles', () {
    const markdown = '''
- [ ] 写 V2 计划
  * [x] 保留缩进
- [ ] **加粗任务**
''';
    final items = parseMarkdownTaskList(markdown)!;

    expect(items.length, 3);
    expect(items[0].checked, isFalse);
    expect(items[1].checked, isTrue);
    expect(items[1].prefix, '  * ');
    expect(items[2].text, '**加粗任务**');

    final toggled = toggleMarkdownTaskListItem(markdown, 0);
    expect(toggled, contains('- [x] 写 V2 计划'));
    expect(toggled, contains('  * [x] 保留缩进'));

    final untoggled = toggleMarkdownTaskListItem(toggled, 1);
    expect(untoggled, contains('  * [ ] 保留缩进'));
    expect(toggleMarkdownTaskListItem(markdown, 99), markdown);
    expect(parseMarkdownTaskList('- 普通列表'), isNull);
  });

  test('noteMetadataFromMarkdown extracts social-style note metadata', () {
    final metadata = noteMetadataFromMarkdown('''---
title: "小红书测试"
source_url: "https://www.xiaohongshu.com/explore/demo"
source_platform: "xiaohongshu"
author: "作者"
created_at: "2026-06-22T08:00:00"
summary: "这是一段摘要"
tags: ["拼豆", "小红书"]
attachments: ["https://cdn.example.com/a.jpg", "https://cdn.example.com/v.mp4"]
---

# 小红书测试

正文
''');

    expect(metadata.title, '小红书测试');
    expect(metadata.author, '作者');
    expect(metadata.platform, 'xiaohongshu');
    expect(metadata.summary, '这是一段摘要');
    expect(metadata.tags, ['拼豆', '小红书']);
    expect(metadata.attachments.length, 2);
    expect(
      firstImageAttachment(metadata.attachments),
      'https://cdn.example.com/a.jpg',
    );
    expect(metadata.createdAt, DateTime(2026, 6, 22, 8));
  });

  test('markdownPreviewDisplayBody truncates only the rendered preview', () {
    final short = '# Short\n\n正文';
    expect(markdownPreviewDisplayBody(short), short);

    final long =
        '# Long\n\n${'正文' * (markdownPreviewDisplayLimit ~/ 2 + 10)}TAIL';
    final preview = markdownPreviewDisplayBody(long);

    expect(
      preview,
      startsWith(long.characters.take(markdownPreviewDisplayLimit).toString()),
    );
    expect(preview, isNot(contains('TAIL')));
    expect(preview, contains('预览已截断以保持编辑流畅'));
    expect(markdownPreviewBody(long), long);
  });

  test('confirmation body review can search and narrow full text', () {
    const markdown = '''
# 第一段

小红书正文里有图片和正文。

## 第二段

公众号正文也有正文。

无关段落。
''';

    expect(countTextMatches(markdown, '正文'), 4);
    expect(countTextMatches(markdown, ''), 0);

    final matches = markdownBlocksMatchingQuery(markdown, '公众号');
    expect(matches, contains('公众号正文也有正文'));
    expect(matches, isNot(contains('小红书正文里有图片')));
    expect(markdownBlocksMatchingQuery(markdown, '不存在'), '没有找到匹配内容。');
  });

  test('AppFlowy markdown round trip keeps common note body semantics', () {
    const markdown = '''
# 标题

正文 **加粗** 和 [链接](https://example.com)。

- 项目一
- 项目二

- [x] 已办
- [ ] 待办

> 引用

![图片](https://cdn.example.com/a.jpg)
''';

    final document = af.markdownToDocument(
      appFlowyMarkdownImportBody(markdown),
    );
    final exported = af.documentToMarkdown(document);

    expect(exported, contains('标题'));
    expect(exported, contains('加粗'));
    expect(exported, contains('https://example.com'));
    expect(exported, contains('项目一'));
    expect(exported, contains('[x] 已办'));
    expect(exported, contains('[ ] 待办'));
    expect(exported, contains('引用'));
    expect(exported, contains('https://cdn.example.com/a.jpg'));
  });

  test(
    'AppFlowy body export can be merged back without losing frontmatter',
    () {
      const original = '''---
title: "Demo"
summary: "旧摘要"
tags: ["旧标签"]
---

# Demo

正文
''';
      final body = markdownPreviewBody(original);
      final document = af.markdownToDocument('$body\n\n## 新段落\n\n更多正文');
      final exportedBody = af.documentToMarkdown(document);
      final updated = replaceMarkdownBody(original, exportedBody);

      expect(updated, startsWith('---\ntitle: "Demo"'));
      expect(updated, contains('summary: "旧摘要"'));
      expect(updated, contains('tags: ["旧标签"]'));
      expect(updated, contains('## 新段落'));
      expect(markdownPreviewBody(updated), isNot(contains('title: "Demo"')));
    },
  );

  test('updateMarkdownAiMetadata refreshes frontmatter and AI summary', () {
    final updated = updateMarkdownAiMetadata(
      markdown: '''---
title: "Demo"
category: "旧分类"
summary: "旧摘要"
tags: ["旧标签"]
---

# Demo

## AI 摘要

旧摘要

## 正文

新的正文内容
''',
      title: '新标题',
      summary: '新摘要',
      category: '新分类',
      tags: const ['AI', '剪藏', 'AI'],
    );

    expect(updated, contains('title: "新标题"'));
    expect(updated, contains('category: "新分类"'));
    expect(updated, contains('# 新标题'));
    expect(updated, contains('summary: "新摘要"'));
    expect(updated, contains('tags: ["AI", "剪藏"]'));
    expect(updated, contains('## AI 摘要\n\n新摘要'));
    expect(updated, contains('## 正文\n\n新的正文内容'));
  });

  test('updateMarkdownAiMetadata adds metadata to plain markdown', () {
    final updated = updateMarkdownAiMetadata(
      markdown: '# Plain\n\n正文',
      title: '手写整理',
      summary: '摘要',
      category: '手写',
      tags: const ['手写笔记'],
    );

    expect(
      updated,
      startsWith(
        '---\ntitle: "手写整理"\ncategory: "手写"\nsummary: "摘要"\ntags: ["手写笔记"]',
      ),
    );
    expect(updated, contains('## AI 摘要\n\n摘要'));
    expect(updated, contains('# 手写整理'));
  });

  test('AI confirmation helpers split tags and replace note heading', () {
    expect(splitAiTags('AI, 剪藏、知识 管理，AI'), ['AI', '剪藏', '知识', '管理']);
    expect(
      replaceMarkdownHeadingTitle('## AI 摘要\n\n摘要\n\n# 旧标题\n\n正文', '新标题'),
      '## AI 摘要\n\n摘要\n\n# 新标题\n\n正文',
    );
    expect(replaceMarkdownHeadingTitle('正文', '新标题'), '# 新标题\n\n正文');
  });

  test('pending AI review keeps recommendations separate until confirmed', () {
    const review = PendingAiReview(
      notePath: '/tmp/note.md',
      enhancement: AiEnhancement(
        title: 'AI 标题',
        summary: 'AI 摘要',
        category: '资料',
        tags: ['AI', '剪藏'],
      ),
      fallbackTitle: '原始标题',
      fallbackTags: ['本地标签'],
    );

    expect(review.notePath, '/tmp/note.md');
    expect(
      preferredAiTitle(review.enhancement.title, review.fallbackTitle),
      'AI 标题',
    );
    expect(review.enhancement.summary, 'AI 摘要');
    expect(review.fallbackTags, ['本地标签']);
  });

  test('AI provider notices distinguish remote config from local fallback', () {
    expect(
      aiProviderConfigReady(baseUrl: '', model: 'step', key: 'key'),
      isFalse,
    );
    expect(
      aiProviderConfigReady(
        baseUrl: 'https://api.example.com/v1',
        model: 'step',
        key: 'key',
      ),
      isTrue,
    );
    expect(aiProviderLocalFallbackNotice(), contains('本地摘要和标签兜底'));
    expect(
      aiProviderRemoteSuccessNotice(
        const AiEnhancement(summary: '摘要完成', tags: ['剪藏', 'AI']),
      ),
      allOf(contains('连通成功'), contains('摘要完成'), contains('剪藏、AI')),
    );
    expect(aiProviderRemoteFailureNotice(Exception('401')), contains('测试未通过'));
    expect(
      openAiCompatibleChatCompletionsUri(
        'https://gateway.example.com/v1',
      ).toString(),
      'https://gateway.example.com/v1/chat/completions',
    );
  });

  test('inferApiFieldMappings detects nested clipping fields', () {
    final fields = inferApiFieldMappings({
      'code': 200,
      'data': {
        'title': '小红书标题',
        'desc': '正文内容',
        'nickname': '作者',
        'images': [
          {'urlDefault': 'https://cdn.example.com/a.jpg'},
        ],
      },
      'video': [
        {'masterUrl': 'https://cdn.example.com/a.mp4'},
      ],
    });

    expect(fields['title'], 'data.title');
    expect(fields['content'], 'data.desc');
    expect(fields['author'], 'data.nickname');
    expect(fields['images'], 'data.images[].urlDefault');
    expect(fields['video'], 'video[].masterUrl');
  });

  test('inferApiWorkflowDraft builds reusable config from docs', () {
    final draft = inferApiWorkflowDraft(
      name: '小红书自定义',
      endpoint: '',
      source: '''
curl -X POST https://api.example.com/xhs \\
  -H 'Authorization: Bearer test-token' \\
  -H 'Content-Type: application/json' \\
  -d '{"link":"{url}"}'
timeout: 30 seconds
retry: 2

```json
{"success":true,"result":{"title":"标题","content":"正文","author":"作者","pics":["https://cdn.example.com/p.webp"]}}
```
''',
    );

    expect(draft.method, 'POST');
    expect(draft.endpoint, 'https://api.example.com/xhs');
    expect(draft.successRule, 'success == true');
    expect(draft.headers['Authorization'], 'Bearer test-token');
    expect(draft.bodyTemplate, '{"link":"{url}"}');
    expect(draft.timeoutSeconds, 30);
    expect(draft.retryCount, 2);
    expect(draft.inputKinds, {'link'});
    expect(
      workflowRequestBody(draft, 'https://xhslink.com/a'),
      '{"link":"https://xhslink.com/a"}',
    );
    expect(draft.fields['title'], 'result.title');
    expect(draft.fields['content'], 'result.content');
    expect(draft.fields['images'], 'result.pics[]');
    expect(draft.prettyJson(), contains('"success_rule": "success == true"'));
  });

  test('mergeCurlIntoWorkflowDraft fills editable request config', () {
    const current = ApiWorkflowDraft(
      name: '已有工作流',
      method: 'GET',
      endpoint: 'https://old.example.com',
      successRule: 'HTTP 2xx',
      fields: {'title': 'data.title'},
      notes: '',
      headers: {'x-existing': 'keep'},
      queryParams: {'old': '1'},
      enabled: true,
      testPassed: true,
    );

    final merged = mergeCurlIntoWorkflowDraft(current, '''
curl -X POST 'https://api.example.com/extract?mode=full&lang=zh' \\
  -H 'Authorization: Bearer fixture-token-2974' \\
  -H 'Content-Type: application/json' \\
  -d '{"url":"{url}"}'
''');

    expect(merged.name, '已有工作流');
    expect(merged.method, 'POST');
    expect(merged.endpoint, 'https://api.example.com/extract');
    expect(merged.headers['x-existing'], 'keep');
    expect(merged.headers['Authorization'], 'Bearer fixture-token-2974');
    expect(merged.queryParams['old'], '1');
    expect(merged.queryParams['mode'], 'full');
    expect(merged.queryParams['lang'], 'zh');
    expect(merged.bodyTemplate, '{"url":"{url}"}');
    expect(merged.parameterRoles['body.url'], 'input_object');
    expect(merged.enabled, isFalse);
    expect(merged.testPassed, isFalse);
  });

  test('saved workflow maps API response into capture payload', () {
    final draft = ApiWorkflowDraft.fromJson({
      'name': '小红书工作流',
      'method': 'GET',
      'endpoint': 'https://api.example.com/extract',
      'success_rule': 'code == 200',
      'fields': {
        'title': 'data.title',
        'content': 'data.desc',
        'author': 'data.user.nickname',
        'source_url': 'data.url',
        'images': 'data.images[].urlDefault',
        'video': 'data.video.masterUrl',
        'audio': 'data.audio.url',
        'summary': 'data.summary',
        'tags': 'data.tags[]',
      },
      'response_roles': {'video': 'videos', 'audio': 'audios'},
      'notes':
          'mdall_body_template_fields: title, summary, content, images, videos, audios, tags, source_url',
    });
    final response = {
      'code': 200,
      'data': {
        'title': '标题',
        'desc': '正文',
        'url': 'https://www.xiaohongshu.com/explore/demo',
        'summary': 'AI 摘要',
        'tags': ['小红书', '剪藏'],
        'user': {'nickname': '作者'},
        'images': [
          {'urlDefault': 'https://cdn.example.com/1.jpg'},
          {'urlDefault': 'https://cdn.example.com/2.jpg'},
        ],
        'video': {'masterUrl': 'https://cdn.example.com/v.mp4'},
        'audio': {'url': 'https://cdn.example.com/a.mp3'},
      },
    };

    expect(workflowResponseLooksSuccessful(draft, response), isTrue);
    final mapped = mapWorkflowResponse(draft, response);

    expect(mapped['title'], '标题');
    expect(mapped['content'], contains('正文'));
    expect(mapped['content'], contains('AI 摘要'));
    expect(mapped['content'], contains('![](https://cdn.example.com/1.jpg)'));
    expect(
      mapped['content'],
      contains('- [视频](https://cdn.example.com/v.mp4)'),
    );
    expect(
      mapped['content'],
      contains('- [音频](https://cdn.example.com/a.mp3)'),
    );
    expect(mapped['content'], contains('#小红书 #剪藏'));
    expect(
      mapped['content'],
      contains('[原文链接](https://www.xiaohongshu.com/explore/demo)'),
    );
    expect(mapped['author'], '作者');
    expect(mapped['source_url'], 'https://www.xiaohongshu.com/explore/demo');
    expect(mapped['summary'], 'AI 摘要');
    expect(mapped['images'], [
      'https://cdn.example.com/1.jpg',
      'https://cdn.example.com/2.jpg',
    ]);
    expect(mapped['videos'], ['https://cdn.example.com/v.mp4']);
    expect(mapped['audios'], ['https://cdn.example.com/a.mp3']);
    expect(mapped['tags'], ['小红书', '剪藏']);
    expect(
      mapped['attachments'],
      containsAll([
        'https://cdn.example.com/1.jpg',
        'https://cdn.example.com/2.jpg',
        'https://cdn.example.com/v.mp4',
        'https://cdn.example.com/a.mp3',
      ]),
    );
    final preview = workflowMappedPreview(mapped);
    expect(preview['title'], '标题');
    expect(preview['attachments'], contains('https://cdn.example.com/1.jpg'));
    expect(preview['attachments'], contains('https://cdn.example.com/v.mp4'));
  });

  test('saved workflow converts html response content into markdown', () {
    final draft = ApiWorkflowDraft.fromJson({
      'name': 'HTML 工作流',
      'method': 'GET',
      'endpoint': 'https://api.example.com/extract',
      'success_rule': 'code == 200',
      'fields': {
        'title': 'data.title',
        'content': 'data.html',
        'summary': 'data.summary',
      },
      'notes': 'mdall_body_template_fields: title, summary, content',
    });
    final response = {
      'code': 200,
      'data': {
        'title': 'HTML 标题',
        'summary': '<p>这是一段 <strong>摘要</strong></p>',
        'html': '''
<article>
  <h2>正文标题</h2>
  <p>访问 <a href="https://example.com">官网</a></p>
  <ul><li>第一点</li><li>第二点</li></ul>
  <img src="https://cdn.example.com/cover.jpg" alt="封面">
</article>
''',
      },
    };

    final mapped = mapWorkflowResponse(draft, response);
    final content = mapped['content'].toString();

    expect(content, contains('# HTML 标题'));
    expect(content, contains('这是一段 摘要'));
    expect(content, contains('## 正文标题'));
    expect(content, contains('[官网](https://example.com)'));
    expect(content, contains('- 第一点'));
    expect(content, contains('- 第二点'));
    expect(content, contains('![封面](https://cdn.example.com/cover.jpg)'));
    expect(content, isNot(contains('<article>')));
    expect(content, isNot(contains('<p>')));
  });

  test('workflow success rules support response aliases status and exists', () {
    final response = {
      'code': 200,
      'success': true,
      'data': {'title': '标题'},
    };
    ApiWorkflowDraft draft(String rule) => ApiWorkflowDraft.fromJson({
      'name': '成功规则',
      'method': 'GET',
      'endpoint': 'https://api.example.com/extract',
      'success_rule': rule,
      'fields': {'title': 'data.title'},
    });

    expect(
      workflowResponseLooksSuccessful(
        draft('response.code == 200'),
        response,
        statusCode: 200,
      ),
      isTrue,
    );
    expect(
      workflowResponseLooksSuccessful(
        draft('HTTP 2xx && exists(data.title)'),
        response,
        statusCode: 204,
      ),
      isTrue,
    );
    expect(
      workflowResponseLooksSuccessful(
        draft('http.status == 200 && data.title exists'),
        response,
        statusCode: 200,
      ),
      isTrue,
    );
    expect(
      workflowResponseLooksSuccessful(
        draft('HTTP 2xx && exists(data.missing)'),
        response,
        statusCode: 200,
      ),
      isFalse,
    );
    expect(
      workflowResponseLooksSuccessful(
        draft('http.status == 200'),
        response,
        statusCode: 500,
      ),
      isFalse,
    );
  });

  test('ApiWorkflowDraft copyWith keeps manual field mapping edits', () {
    const draft = ApiWorkflowDraft(
      name: '工作流',
      method: 'GET',
      endpoint: 'https://api.example.com/old',
      successRule: 'code == 200',
      fields: {'title': 'data.title', 'content': 'data.desc'},
      notes: 'note',
    );

    final edited = draft.copyWith(
      method: 'POST',
      endpoint: 'https://api.example.com/new/{url}',
      fields: {
        ...draft.fields,
        'content': 'result.markdown',
        'images': 'result.assets[].url',
      },
    );

    expect(edited.name, '工作流');
    expect(edited.method, 'POST');
    expect(edited.endpoint, 'https://api.example.com/new/{url}');
    expect(edited.fields['title'], 'data.title');
    expect(edited.fields['content'], 'result.markdown');
    expect(edited.fields['images'], 'result.assets[].url');
    expect(edited.prettyJson(), contains('"images": "result.assets[].url"'));
  });

  test('ApiWorkflowDraft persists enabled state', () {
    final legacy = ApiWorkflowDraft.fromJson({
      'name': '旧工作流',
      'method': 'GET',
      'endpoint': 'https://api.example.com/extract',
      'fields': {'title': 'title'},
    });
    final disabled = legacy.copyWith(enabled: false);
    final restored = ApiWorkflowDraft.fromJson(disabled.toJson());

    expect(legacy.enabled, isTrue);
    expect(restored.enabled, isFalse);
    expect(disabled.prettyJson(), contains('"enabled": false'));
  });

  test('ApiWorkflowDraft persists workflow semantics and test gate', () {
    final draft = ApiWorkflowDraft.fromJson({
      'name': '语义工作流',
      'method': 'POST',
      'endpoint': 'https://api.example.com/extract',
      'primary_type': 'link_capture',
      'priority': 2,
      'enabled': false,
      'test_passed': false,
      'headers': {'Authorization': 'Bearer fixture-token-2838'},
      'body_template': '{"url":"{url}","mode":"full"}',
      'fields': {'body_text': 'data.body', 'pics': 'data.images[].url'},
      'parameter_roles': {
        'headers.Authorization': 'credential',
        'body.url': 'input_object',
        'body.mode': 'runtime_choice',
      },
      'parameter_options': {
        'body.mode': ['full', 'brief'],
      },
      'response_roles': {'body_text': 'content', 'pics': 'images'},
    });
    final restored = ApiWorkflowDraft.fromJson(draft.toJson());

    expect(restored.primaryType, 'link_capture');
    expect(restored.priority, 2);
    expect(restored.enabled, isFalse);
    expect(restored.testPassed, isFalse);
    expect(restored.parameterRoles['headers.Authorization'], 'credential');
    expect(restored.parameterRoles['body.url'], 'input_object');
    expect(restored.parameterOptions['body.mode'], ['full', 'brief']);
    expect(restored.responseRoles['body_text'], 'content');
  });

  test('workflowDraftCanEnable invalidates stale passed tests after edits', () {
    const draft = ApiWorkflowDraft(
      name: '已测试工作流',
      method: 'POST',
      endpoint: 'https://api.example.com/extract',
      successRule: 'HTTP 2xx',
      fields: {'content': 'data.content'},
      notes: '',
      enabled: true,
      testPassed: true,
    );
    const successfulCurrentTest = ApiTestResult(
      ok: true,
      message: 'ok',
      mapped: {'content': '正文'},
      previewJson: '{}',
    );

    expect(
      workflowDraftCanEnable(
        draft: draft,
        testResult: null,
        dirtySinceTest: false,
      ),
      isTrue,
    );
    expect(
      workflowDraftCanEnable(
        draft: draft,
        testResult: null,
        dirtySinceTest: true,
      ),
      isFalse,
    );
    expect(
      workflowDraftCanEnable(
        draft: draft.copyWith(testPassed: false, enabled: false),
        testResult: successfulCurrentTest,
        dirtySinceTest: false,
      ),
      isTrue,
    );
    expect(
      workflowDraftCanEnable(
        draft: draft.copyWith(testPassed: false, enabled: false),
        testResult: successfulCurrentTest,
        dirtySinceTest: true,
      ),
      isFalse,
    );
  });

  test('ApiWorkflowDraft copyWith persists editable identity fields', () {
    final draft =
        ApiWorkflowDraft.fromJson({
          'name': '旧工作流',
          'method': 'GET',
          'endpoint': 'https://old.example.com',
          'primary_type': 'link_capture',
          'input_kinds': ['link'],
        }).copyWith(
          name: '新工作流',
          endpoint: 'https://new.example.com/extract',
          primaryType: 'image_ocr',
          inputKinds: {'image'},
        );
    final restored = ApiWorkflowDraft.fromJson(draft.toJson());

    expect(restored.name, '新工作流');
    expect(restored.endpoint, 'https://new.example.com/extract');
    expect(restored.primaryType, 'image_ocr');
    expect(restored.inputKinds, {'image'});
  });

  test('workflow semantic roles drive response mapping', () {
    final draft = ApiWorkflowDraft.fromJson({
      'name': '语义映射',
      'method': 'GET',
      'endpoint': 'https://api.example.com/extract',
      'fields': {
        'headline': 'payload.name',
        'body_text': 'payload.markdown',
        'pics': 'payload.assets[].src',
      },
      'response_roles': {
        'headline': 'title',
        'body_text': 'content',
        'pics': 'images',
      },
    });

    final mapped = mapWorkflowResponse(draft, {
      'payload': {
        'name': '标题',
        'markdown': '正文',
        'assets': [
          {'src': 'https://cdn.example.com/1.jpg'},
        ],
      },
    });

    expect(mapped['title'], '标题');
    expect(mapped['content'], '正文');
    expect(mapped['attachments'], ['https://cdn.example.com/1.jpg']);
  });

  test('workflow request parameter roles are inferred from templates', () {
    final draft = ApiWorkflowDraft.fromJson({
      'name': '参数语义',
      'method': 'POST',
      'endpoint': 'https://api.example.com/extract',
      'headers': {'Authorization': 'Bearer fixture-token-2974'},
      'query_params': {'url': '{url_encoded}'},
      'body_template': '{"file":"{attachment_url}","mode":"full"}',
    });
    final roles = inferWorkflowParameterRoles(draft);

    expect(roles['headers.Authorization'], 'credential');
    expect(roles['query.url'], 'input_object');
    expect(roles['body.file'], 'input_object');
    expect(roles['body.mode'], 'fixed_value');
  });

  test('workflow request parameter values update structured body text', () {
    expect(
      workflowHeadersText({
        ...parseWorkflowHeaders('Authorization: Bearer old'),
        'Authorization': 'Bearer fixture-token-2990',
      }),
      'Authorization: Bearer fixture-token-2990',
    );
    expect(
      workflowQueryText({
        ...parseWorkflowQueryParams('url={url}\nmode=brief'),
        'mode': 'full',
      }),
      'url={url}\nmode=full',
    );
    expect(
      updateWorkflowBodyParameterText(
        bodyTemplate: '{"url":"{url}","mode":"brief"}',
        name: 'mode',
        value: 'full',
      ),
      '{"url":"{url}","mode":"full"}',
    );
    expect(
      updateWorkflowBodyParameterText(
        bodyTemplate: 'url={url_encoded}&mode=brief',
        name: 'mode',
        value: 'full',
      ),
      'url={url_encoded}&mode=full',
    );
    expect(
      updateWorkflowBodyParameterText(
        bodyTemplate: '',
        name: 'url',
        value: '{url}',
      ),
      '{"url":"{url}"}',
    );
  });

  test('workflow runtime choices override request parameters before call', () {
    final draft = ApiWorkflowDraft.fromJson({
      'name': '运行时选择',
      'method': 'POST',
      'endpoint': 'https://api.example.com/extract',
      'headers': {'Authorization': 'Bearer fixture-token-2974', 'X-Mode': 'brief'},
      'query_params': {'quality': 'low'},
      'body_template': '{"url":"{url}","mode":"brief"}',
      'parameter_roles': {
        'headers.X-Mode': 'runtime_choice',
        'query.quality': 'runtime_choice',
        'body.mode': 'runtime_choice',
      },
      'parameter_options': {
        'headers.X-Mode': ['brief', 'full'],
        'query.quality': ['low', 'high'],
        'body.mode': ['brief', 'full'],
      },
    });

    expect(workflowRuntimeChoiceParameters(draft).keys, {
      'headers.X-Mode',
      'query.quality',
      'body.mode',
    });
    expect(workflowParameterDisplayName('body.mode'), '请求体 mode');

    final applied = applyWorkflowRuntimeChoices(draft, const {
      'headers.X-Mode': 'full',
      'query.quality': 'high',
      'body.mode': 'full',
    });

    expect(applied.headers['Authorization'], 'Bearer fixture-token-2974');
    expect(applied.headers['X-Mode'], 'full');
    expect(applied.queryParams['quality'], 'high');
    expect(applied.bodyTemplate, '{"url":"{url}","mode":"full"}');
    expect(
      workflowRequestBody(applied, 'https://example.com/a'),
      contains('"mode":"full"'),
    );
  });

  test('workflowDraftFileName keeps saved workflow names portable', () {
    expect(
      workflowDraftFileName(
        ApiWorkflowDraft.fromJson({'name': '小红书: API/解析?'}),
        now: DateTime(2026, 1, 2, 3, 4, 5),
      ),
      '20260102-030405-小红书- API-解析-.json',
    );
    expect(
      workflowDraftFileName(
        ApiWorkflowDraft.fromJson({'name': '   '}),
        now: DateTime(2026, 1, 2, 3, 4, 5),
      ),
      '20260102-030405-mdAll-note.json',
    );
    expect(
      workflowDraftFileName(
        ApiWorkflowDraft.fromJson({'name': 'a' * 120}),
        now: DateTime(2026, 1, 2, 3, 4, 5),
      ).length,
      lessThanOrEqualTo('20260102-030405-'.length + 80 + '.json'.length),
    );
  });

  test('WorkflowCreatorSession persists unfinished API creation state', () {
    final session = WorkflowCreatorSession(
      id: 'session-1',
      type: 'image_to_text',
      name: '图片 OCR',
      instructions: 'POST /ocr image_url={image_url}',
      messages: const [
        WorkflowCreatorSessionMessage(isUser: false, text: '先粘贴文档'),
        WorkflowCreatorSessionMessage(isUser: true, text: 'POST /ocr'),
      ],
      draft: const ApiWorkflowDraft(
        name: '图片 OCR',
        method: 'POST',
        endpoint: 'https://api.example.com/ocr',
        successRule: 'success == true',
        fields: {'content': 'data.text'},
        notes: '',
        enabled: false,
        testPassed: false,
      ),
      testInput: 'https://cdn.example.com/a.jpg',
      updatedAt: DateTime(2026, 6, 27, 1, 30),
    );
    final restored = WorkflowCreatorSession.fromJson(session.toJson());

    expect(restored.id, 'session-1');
    expect(restored.type, 'image_to_text');
    expect(restored.instructions, contains('image_url'));
    expect(restored.messages.map((message) => message.text), [
      '先粘贴文档',
      'POST /ocr',
    ]);
    expect(restored.draft?.endpoint, 'https://api.example.com/ocr');
    expect(restored.draft?.enabled, isFalse);
    expect(restored.testInput, 'https://cdn.example.com/a.jpg');
    expect(workflowCreatorSessionFileName(restored), 'session-1-图片 OCR.json');
  });

  test('sortedWorkflowCreatorSessionFiles keeps newest drafts first', () async {
    final dir = await Directory.systemTemp.createTemp('mdall-workflow-drafts-');
    addTearDown(() => dir.delete(recursive: true));

    final oldFile = File('${dir.path}/old.json');
    final newFile = File('${dir.path}/new.json');
    await oldFile.writeAsString('{}');
    await newFile.writeAsString('{}');
    await oldFile.setLastModified(DateTime(2026, 1, 1));
    await newFile.setLastModified(DateTime(2026, 1, 2));
    await File('${dir.path}/ignore.txt').writeAsString('{}');

    final sorted = sortedWorkflowCreatorSessionFiles(dir);

    expect(sorted.map((file) => p.basename(file.path)), [
      'new.json',
      'old.json',
    ]);
  });

  test(
    'sortedWorkflowJsonFiles keeps all workflow candidates in newest order',
    () async {
      final dir = await Directory.systemTemp.createTemp('mdall-workflows-');
      addTearDown(() => dir.delete(recursive: true));

      final files = <File>[];
      for (var i = 0; i < 7; i += 1) {
        final extension = i == 2 ? 'JSON' : 'json';
        final file = File('${dir.path}/workflow-$i.$extension');
        await file.writeAsString('{"name":"$i"}');
        await file.setLastModified(DateTime(2026, 1, 2, 3, i));
        files.add(file);
      }
      await File('${dir.path}/notes.txt').writeAsString('ignore');

      final sorted = sortedWorkflowJsonFiles(dir);

      expect(sorted.length, 7);
      expect(sorted.first.path, files.last.path);
      expect(sorted.last.path, files.first.path);
      expect(
        sorted.map((file) => p.extension(file.path).toLowerCase()).toSet(),
        {'.json'},
      );
    },
  );

  test('sortedWorkflowJsonFiles respects manual workflow priority', () async {
    final dir = await Directory.systemTemp.createTemp('mdall-workflows-');
    addTearDown(() => dir.delete(recursive: true));

    final low = File('${dir.path}/low.json');
    final high = File('${dir.path}/high.json');
    await low.writeAsString(
      ApiWorkflowDraft.fromJson({
        'name': '低优先级',
        'primary_type': 'link_capture',
        'priority': 9,
      }).prettyJson(),
    );
    await high.writeAsString(
      ApiWorkflowDraft.fromJson({
        'name': '高优先级',
        'primary_type': 'link_capture',
        'priority': 1,
      }).prettyJson(),
    );

    final sorted = sortedWorkflowJsonFiles(dir);

    expect(p.basename(sorted.first.path), 'high.json');
    expect(p.basename(sorted.last.path), 'low.json');
  });

  test('normalizedWorkflowMethod keeps editable method safe', () {
    expect(normalizedWorkflowMethod('post'), 'POST');
    expect(normalizedWorkflowMethod('PATCH'), 'PATCH');
    expect(normalizedWorkflowMethod('trace'), 'GET');
    final restored = ApiWorkflowDraft.fromJson({
      'name': '方法测试',
      'method': 'delete',
      'endpoint': 'https://api.example.com/delete',
    });
    expect(restored.method, 'DELETE');
  });

  test('request designer summarizes and inserts workflow variables', () {
    final controller = TextEditingController(text: 'https://api.example.com/');
    controller.selection = TextSelection.collapsed(
      offset: controller.text.length,
    );
    insertWorkflowToken(controller, '{url_encoded}');

    expect(controller.text, 'https://api.example.com/{url_encoded}');
    expect(workflowVariableTokens, contains('{attachment_url}'));
    expect(workflowVariableTokens, contains('{file_name}'));
    expect(
      requestDesignerSummary(
        ApiWorkflowDraft(
          name: '请求配置',
          method: 'POST',
          endpoint: 'https://api.example.com',
          successRule: 'success == true',
          notes: '测试请求设计器',
          headers: const {'Authorization': 'Bearer fixture-token-2974'},
          queryParams: const {'url': '{url_encoded}'},
          bodyTemplate: '{"file":"{attachment_url}"}',
          fields: const {'title': 'data.title', 'content': 'data.content'},
          inputKinds: const {'image'},
        ),
      ),
      'POST · Headers 1 · Query 1 · Body · image · 字段 2',
    );
  });

  test('workflow creator constrains type prompt and body template notes', () {
    expect(workflowCreatorTypeLabel('media_to_text'), '音频/视频转文字');
    expect(workflowCreatorInputKinds('word_to_markdown'), {'document'});
    expect(workflowCreatorDefaultName('link_capture'), '链接内容抓取工作流');
    expect(
      workflowCreatorInitialMessage('image_to_text'),
      contains('图片 OCR API'),
    );
    expect(
      workflowCreatorInitialMessage('link_capture'),
      contains('测试通过前不会启用'),
    );

    final prompt = workflowCreatorPrompt(
      type: 'image_to_text',
      instructions: 'POST /ocr，image_url 是图片地址，返回 data.text',
    );

    expect(prompt, contains('工作流类型：image_to_text（图片转文字）'));
    expect(prompt, contains('认证凭据'));
    expect(prompt, contains('被处理对象'));
    expect(prompt, contains('data.text'));

    final notes = upsertWorkflowBodyTemplateNotes(
      notes: '已有说明',
      fields: const ['title', 'content', 'images'],
      renderModes: const {'images': 'links'},
    );

    expect(parseWorkflowBodyTemplateFields(notes), [
      'title',
      'content',
      'images',
    ]);
    expect(parseWorkflowBodyTemplateRenderModes(notes), {'images': 'links'});
    expect(notes, contains(workflowBodyTemplateNotesMarker));
    expect(notes, contains(workflowBodyTemplateRenderModesMarker));

    final routedNotes = upsertWorkflowUrlMatchRulesNotes(
      notes: notes,
      rules: const ['*toutiao.com*', 'mp.weixin.qq.com'],
    );
    final draft = ApiWorkflowDraft(
      name: '头条剪藏',
      method: 'GET',
      endpoint: 'https://example.com',
      successRule: 'HTTP 2xx',
      fields: const {},
      notes: routedNotes,
    );
    expect(
      workflowMatchesUrl(draft, 'https://www.toutiao.com/article/1'),
      true,
    );
    expect(workflowMatchesUrl(draft, 'https://example.com/article/1'), false);
    expect(workflowUrlMatchSpecificity(draft, 'https://www.toutiao.com/a'), 1);
  });

  test('workflow creator can revise an existing draft from chat requests', () {
    final draft = ApiWorkflowDraft(
      name: '今日头条抓取',
      method: 'GET',
      endpoint: 'https://api.example.com/fetch',
      successRule: 'code == 200',
      fields: const {
        'title': 'data.title',
        'body': 'data.article.text',
        'images': 'data.images[].url',
      },
      responseRoles: const {'title': 'title'},
      notes: upsertWorkflowBodyTemplateNotes(
        notes: '',
        fields: const ['title', 'content', 'images'],
        renderModes: const {'images': 'gallery'},
      ),
    );

    final prompt = workflowCreatorRevisionPrompt(
      type: 'link_capture',
      request: '改成 POST，body 是正文，图片放到正文最后，并匹配 *toutiao.com*',
      currentDraft: draft,
    );

    expect(prompt, contains('当前工作流草稿'));
    expect(prompt, contains('"method": "GET"'));
    expect(prompt, contains('用户修改要求'));
    expect(prompt, contains('*toutiao.com*'));

    final revised = applyLocalWorkflowRevision(draft, prompt);

    expect(revised.method, 'POST');
    expect(revised.responseRoles['body'], 'content');
    expect(parseWorkflowBodyTemplateFields(revised.notes).last, 'images');
    expect(
      parseWorkflowUrlMatchRules(revised.notes),
      contains('*toutiao.com*'),
    );
    expect(revised.enabled, isFalse);
    expect(revised.testPassed, isFalse);
  });

  test(
    'workflow runtime candidates use URL match before priority fallback',
    () {
      ApiWorkflowDraft draft({
        required String name,
        required int priority,
        String notes = '',
        bool enabled = true,
      }) {
        return ApiWorkflowDraft(
          name: name,
          method: 'GET',
          endpoint: 'https://api.example.com',
          successRule: 'HTTP 2xx',
          fields: const {},
          notes: notes,
          enabled: enabled,
          priority: priority,
        );
      }

      final genericHighPriority = draft(name: '通用高优先级', priority: 1);
      final toutiaoLowPriority = draft(
        name: '头条低优先级',
        priority: 9,
        notes: upsertWorkflowUrlMatchRulesNotes(
          notes: '',
          rules: const ['*toutiao.com*'],
        ),
      );
      final wechat = draft(
        name: '微信',
        priority: 0,
        notes: upsertWorkflowUrlMatchRulesNotes(
          notes: '',
          rules: const ['mp.weixin.qq.com'],
        ),
      );
      final disabled = draft(name: '停用', priority: 0, enabled: false);

      final candidates = sortedWorkflowDraftsForInput([
        genericHighPriority,
        toutiaoLowPriority,
        wechat,
        disabled,
      ], 'https://www.toutiao.com/article/1');

      expect(candidates.map((item) => item.name), ['头条低优先级', '通用高优先级']);
      expect(
        workflowMayHandleInput(wechat, 'https://www.toutiao.com/a'),
        false,
      );
      expect(
        workflowMayHandleInput(disabled, 'https://www.toutiao.com/a'),
        false,
      );
    },
  );

  test('API Studio moves workflow creation into a secondary page', () {
    final source = File('lib/main.dart').readAsStringSync();

    expect(source, contains('编辑已有工作流'));
    expect(source, contains('新建工作流'));
    expect(source, contains('日志'));
    expect(source, contains('_editingPresetWorkflow'));
    expect(source, contains('已载入预设，可编辑后另存为用户工作流'));
    expect(source, contains('保存后会另存为用户工作流，不会改写内置模板'));
    expect(source, contains('api-workflow-directory'));
    expect(source, contains('class _WorkflowDirectoryPanel'));
    expect(source, contains('class _WorkflowDirectoryRow'));
    expect(source, contains('工作流目录'));
    expect(source, contains('预设和用户工作流使用同一套目录入口'));
    expect(source, contains('载入编辑'));
    expect(source, contains('api-workflow-logs'));
    expect(source, contains('_workflowLogPageSize = 30'));
    expect(source, contains('_workflowLogScrollController'));
    expect(source, contains('_handleWorkflowLogScroll'));
    expect(source, contains('position.extentAfter > 360'));
    expect(source, contains('setState(_loadMoreWorkflowLogs)'));
    expect(source, contains('_visibleLogCount + _workflowLogPageSize'));
    expect(source, contains('_refreshWorkflowLogs'));
    expect(source, contains('工作流日志已刷新'));
    expect(source, contains('label: const Text(\'刷新\')'));
    expect(source, contains('加载更多日志'));
    expect(source, isNot(contains('widget.diagnostics.take(80)')));
    expect(
      source,
      contains('key: const ValueKey(\'api-workflow-prototype-creator\')'),
    );
    expect(source, contains('class _WorkflowPrototypeAppBar'));
    expect(source, contains('class _WorkflowPrototypeAiMessage'));
    expect(source, contains('class _WorkflowPrototypeUserMessage'));
    expect(source, contains('class _WorkflowPrototypeTypeGrid'));
    expect(source, contains('class _WorkflowPrototypeEditableCard'));
    expect(source, contains('class _WorkflowPrototypeParameterList'));
    expect(source, contains('class _WorkflowPrototypeResponseList'));
    expect(source, contains('class _WorkflowPrototypeResultCard'));
    expect(source, contains('class _WorkflowPrototypePreviewCard'));
    expect(source, contains('你好！我会帮你配置一个新的 API 工作流。'));
    expect(source, contains('请选择你要配置的工作流类型'));
    expect(source, contains('确认无误，完成配置'));
    expect(source, contains('API 调用成功'));
    expect(source, contains('预览效果'));
    expect(source, contains('workflowCreatorTypeLabel(type)'));
    expect(source, contains('_workflowPrototypePrimaryLabel'));
    expect(source, contains('_workflowPrototypeRequestStep'));
    expect(source, contains('_workflowPrototypeResponseStep'));
    expect(source, contains('_workflowPrototypeTestStep'));
    expect(source, contains('高级模式'));
    expect(source, contains('_workflowCreationStep'));
    expect(source, contains('class _WorkflowCreationRequestPanel'));
    expect(source, contains('创建阶段只确认核心请求信息'));
    expect(source, contains('class _WorkflowCreationStepBar'));
    expect(source, contains('workflowCreationStepLabels'));
    expect(source, contains('创建过程分步确认'));
    expect(source, contains("'类型'"));
    expect(source, contains("'名称'"));
    expect(source, contains("'说明'"));
    expect(source, contains("'请求参数'"));
    expect(source, contains("'返回参数'"));
    expect(source, contains("'测试预览'"));
    expect(source, contains('当前：'));
    expect(source, contains('基础请求'));
    expect(source, contains('发送参数'));
    expect(source, contains('返回内容'));
    expect(source, contains('Markdown 模板'));
    expect(source, contains('测试结果'));
    expect(source, contains('新增 Header'));
    expect(source, contains('新增 Query'));
    expect(source, contains('新增 Body'));
    expect(source, contains('新增返回字段'));
    expect(source, contains('删除参数'));
    expect(source, contains('删除返回字段'));
    expect(source, contains('预览 Markdown'));
    expect(source, contains('导入 cURL'));
    expect(source, contains('发送 URL 参数'));
    expect(source, contains('发送请求头'));
    expect(source, contains('发送请求体'));
    expect(source, contains('返回字段路径（高级）'));
    expect(source, contains('class _RequestDesignerCollapsedSummary'));
    expect(source, contains('class _WorkflowRequestSection'));
    expect(source, contains('class _WorkflowVariableChips'));
    expect(source, contains('JSON Body'));
    expect(source, contains('Form Body'));
    expect(source, isNot(contains('从文档生成配置')));
    expect(source, contains('AI 新增工作流'));
    expect(source, contains('未完成草稿'));
    expect(source, contains('class _WorkflowCreatorSessionTile'));
    expect(source, contains('onSaveCreatorSession'));
    expect(source, contains('Workflows\', \'Drafts'));
    expect(source, contains('workflowCreatorInitialMessage(type)'));
    expect(source, contains('messages.skip(messages.length - 12)'));
    expect(source, contains('发送修改给 AI'));
    expect(source, contains('workflowCreatorRevisionPrompt'));
    expect(source, contains('baseDraft: refiningDraft ? currentDraft : null'));
    expect(source, contains('applyLocalWorkflowRevision'));
    expect(source, contains('class _WorkflowParameterSemanticsPanel'));
    expect(source, contains('class _WorkflowResponseSemanticsPanel'));
    expect(source, contains('onValueChanged'));
    expect(source, contains('凭据值'));
    expect(source, contains('固定参数值'));
    expect(source, contains('运行时由用户提交的链接、文件或媒体自动填入'));
    expect(source, contains('showWorkflowRuntimeChoiceDialog'));
    expect(source, contains('_confirmWorkflowRuntimeChoices'));
    expect(source, contains('取消后不会发送 API 请求'));
    expect(source, contains('测试当前配置前，请选择本次测试要发送的参数'));
    expect(source, contains('已取消测试，没有发送 API 请求'));
    expect(source, contains("confirmLabel: '开始测试'"));
    expect(source, contains('applyWorkflowRuntimeChoices'));
    expect(source, contains('_draftDirtySinceTest'));
    expect(source, contains('workflowDraftCanEnable'));
    expect(source, contains('setState(_markDraftDirty)'));
    expect(source, contains('class _WorkflowBodyTemplatePanel'));
    expect(source, contains('class _WorkflowUrlMatchRulesPanel'));
    expect(source, contains('_duplicateWorkflow'));
    expect(source, contains('_deleteWorkflow'));
    expect(source, contains('onUpdateWorkflowDraft'));
    expect(
      source,
      contains(
        'await widget.onUpdateWorkflowDraft(editingWorkflow, savedDraft)',
      ),
    );
    expect(source, contains('工作流已更新并启用'));
    expect(source, contains('_studioSection = _ApiStudioSection.workflows'));
    expect(source, contains('tooltip: \'复制工作流\''));
    expect(source, contains('tooltip: \'删除工作流\''));
    expect(source, contains('工作流已复制为草稿，测试通过后才能启用'));
    expect(source, contains('删除工作流？'));
    expect(source, contains('class _ApiStudioMenuCard'));
    expect(source, contains('class _WorkflowLogTile'));
    expect(source, contains('class _WorkflowSingleDiagnosticPanel'));
    expect(source, contains('workflowDiagnosticIdentity(selected)'));
    expect(
      source,
      contains('onDebug: () => widget.onDebugDiagnostics(selected)'),
    );
    expect(source, contains('initialCreatorType'));
    expect(source, contains('creatorRequestId'));
    expect(source, contains('_openRequestedCreatorAfterBuild'));
  });

  test('missing provider and capability prompts route to configuration', () {
    final source = File('lib/main.dart').readAsStringSync();

    expect(source, contains('_ensureAiProviderConfigured'));
    expect(source, contains('AI Provider 尚未配置'));
    expect(source, contains('SettingsSection.ai'));
    expect(source, contains('_ensureWorkflowConfigured'));
    expect(source, contains('服务尚未配置'));
    expect(source, contains('去配置服务能力'));
    expect(source, contains('SettingsSection.workflow'));
    expect(source, contains('_confirmLinkCaptureCapability'));
    expect(source, contains('_callCapability'));
    expect(source, contains('generic_web_clip'));
    expect(source, contains('_ensureS3Configured'));
    expect(source, contains('SettingsSection.s3'));
  });

  test(
    'editor header scrolls with AppFlowy body instead of staying frozen',
    () {
      final source = File('lib/main.dart').readAsStringSync();

      expect(source, contains('CustomScrollView'));
      expect(source, contains('SliverToBoxAdapter(child: pageHeader)'));
      expect(source, contains('shrinkWrap: widget.shrinkWrap'));
    },
  );

  test('editor chrome uses compact shared insets', () {
    final source = File('lib/main.dart').readAsStringSync();

    expect(source, contains('const double _editorContentInsetDesktop = 18'));
    expect(source, contains('const double _editorContentInsetCompact = 16'));
    expect(source, contains('horizontalInset: compact'));
    expect(source, contains('fontSize: 17'));
    expect(source, contains('minimumSize: const Size(0, 34)'));
    expect(source, contains('SizedBox.square'));
    expect(source, contains('dimension: 34'));
  });

  test('top bar and article hover use stable desktop layout feedback', () {
    final source = File('lib/main.dart').readAsStringSync();

    expect(source, contains('alignment: Alignment.centerRight'));
    expect(
      source,
      contains('constraints: const BoxConstraints(maxWidth: 140)'),
    );
    expect(source, contains('class _MacArticleListTileState'));
    expect(source, contains('class _HoverableCardState'));
    expect(source, contains('hoverColor: Colors.transparent'));
    expect(
      source,
      isNot(
        contains(
          'duration: const Duration(milliseconds: 140),\n'
          '          curve: Curves.easeOutCubic,\n'
          '          transform: Matrix4.translationValues',
        ),
      ),
    );
  });

  test('settings auto save is flushed for APIHz credentials', () {
    final source = File('lib/main.dart').readAsStringSync();

    expect(
      source,
      contains(
        'class _MdAllHomeState extends State<MdAllHome> with WidgetsBindingObserver',
      ),
    );
    expect(source, contains('bool _settingsAutoSavePending = false'));
    expect(source, contains('Future<bool> _flushSettingsAutoSave()'));
    expect(source, contains('didChangeAppLifecycleState'));
    expect(source, contains('await _flushSettingsAutoSave()'));
    expect(source, contains('接口盒子凭据会随设置自动保存到本机配置存储'));
    expect(source, contains('Map<String, String>? _macLocalSettingsCache'));
    expect(source, contains('Future<File> _macLocalSettingsFile()'));
    expect(
      source,
      contains('Future<Map<String, String>> _readMacLocalSettings()'),
    );
    expect(source, contains('Future<void> _writeMacLocalSettings'));
    expect(source, contains('if (Platform.isMacOS)'));
    expect(source, contains('key: \'apihz_id\''));
    expect(source, contains('key: \'apihz_key\''));
  });

  test('settings sidebar keeps section state across rebuilds', () {
    final source = File('lib/main.dart').readAsStringSync();

    expect(source, contains('class _SettingsView extends StatefulWidget'));
    expect(source, contains('late final ValueNotifier<SettingsSection>'));
    expect(
      source,
      contains('late final Map<SettingsSection, GlobalKey> sectionKeys'),
    );
    expect(source, contains('void didUpdateWidget'));
    expect(source, contains('selectedSettingsSection.dispose()'));
    expect(source, contains('_scheduleInitialSectionScroll()'));
    expect(
      source,
      isNot(
        contains(
          'final selectedSettingsSection = ValueNotifier(initialSection)',
        ),
      ),
    );
  });

  test(
    'tool navigation closes only drawers and keeps settings targets explicit',
    () {
      final source = File('lib/main.dart').readAsStringSync();
      final homeState = RegExp(
        r'class _MdAllHomeState[\s\S]*?final List<_MdAllToastHandle>',
      ).firstMatch(source)!.group(0)!;
      final sideMenu = RegExp(
        r'class _SideMenu[\s\S]*?class _AppMark',
      ).firstMatch(source)!.group(0)!;

      expect(homeState, contains('void _closeNavigationDrawer()'));
      expect(homeState, contains('scaffold?.isDrawerOpen == true'));
      expect(homeState, contains('scaffold!.closeDrawer()'));
      expect(homeState, isNot(contains('Navigator.of(context).maybePop();')));
      expect(sideMenu, contains('onOpenSettingsSection(SettingsSection.s3)'));
      expect(sideMenu, contains('onOpenSettingsSection(SettingsSection.ai)'));
      expect(
        sideMenu,
        contains('onOpenSettingsSection(SettingsSection.vault)'),
      );
      expect(sideMenu, contains('onOpenSettingsSection(SettingsSection.workflow)'));
      expect(sideMenu, isNot(contains('onChange(MdSection.apiStudio)')));
    },
  );

  test(
    'ApiWorkflowDraft persists custom headers body template and input kinds',
    () {
      final draft = ApiWorkflowDraft.fromJson({
        'name': '鉴权工作流',
        'method': 'POST',
        'endpoint': 'https://api.example.com/extract',
        'headers': {'x-api-key': 'secret', 'Content-Type': 'application/json'},
        'query_params': {
          'id': 'demo',
          'url': '{url_encoded}',
          'file': '{attachment_url}',
        },
        'body_template': '{"url":"{url_encoded}","name":"{file_name}"}',
        'timeout_seconds': 160,
        'retry_count': 9,
        'input_kinds': ['audio', 'image'],
        'fields': {'title': 'data.title'},
      });
      final restored = ApiWorkflowDraft.fromJson(draft.toJson());

      expect(restored.headers['x-api-key'], 'secret');
      expect(restored.queryParams['id'], 'demo');
      expect(restored.queryParams['url'], '{url_encoded}');
      expect(restored.inputKinds, {'audio', 'image'});
      expect(
        restored.bodyTemplate,
        '{"url":"{url_encoded}","name":"{file_name}"}',
      );
      expect(restored.timeoutSeconds, 120);
      expect(restored.retryCount, 5);
      expect(
        workflowRequestBody(restored, 'https://example.com/a b', {
          'file_name': 'voice memo.m4a',
        }),
        '{"url":"https%3A%2F%2Fexample.com%2Fa%20b","name":"voice memo.m4a"}',
      );
      expect(
        workflowHeadersText(
          parseWorkflowHeaders('Authorization: Bearer a\nx-id: 1'),
        ),
        'Authorization: Bearer a\nx-id: 1',
      );
      expect(
        upsertWorkflowHeaderText(
          text: 'authorization: Bearer old\nx-id: 1',
          name: 'Authorization',
          value: 'Bearer fixture-token-2990',
        ),
        'authorization: Bearer fixture-token-2990\nx-id: 1',
      );
      expect(
        upsertWorkflowHeaderText(
          text: 'x-id: 1',
          name: 'x-api-key',
          value: 'secret',
        ),
        'x-id: 1\nx-api-key: secret',
      );
      expect(parseWorkflowQueryParams('id=demo\nurl={url}'), {
        'id': 'demo',
        'url': '{url}',
      });
      expect(
        renderWorkflowQueryParams(
          restored.queryParams,
          'https://example.com/a b',
          {'attachment_url': 'https://cdn.example.com/a.m4a'},
        ),
        {
          'id': 'demo',
          'url': 'https%3A%2F%2Fexample.com%2Fa%20b',
          'file': 'https://cdn.example.com/a.m4a',
        },
      );
      expect(workflowInputKindsText(restored.inputKinds), 'audio, image');
      expect(workflowAppliesToInputKind(restored, '音频'), isTrue);
      expect(workflowAppliesToInputKind(restored, 'pdf'), isFalse);
    },
  );

  test('media workflow helpers classify files and render file variables', () {
    final file = File('/tmp/voice memo.m4a');
    final vars = workflowFileVariables(
      file: file,
      attachmentUrl: 'https://cdn.example.com/voice.m4a',
      inputKind: workflowInputKindForFilePath(file.path),
    );

    expect(workflowInputKindForFilePath('/tmp/photo.heic'), 'image');
    expect(workflowInputKindForFilePath('/tmp/movie.mp4'), 'video');
    expect(workflowInputKindForFilePath('/tmp/report.pdf'), 'pdf');
    expect(workflowInputKindForFilePath('/tmp/sheet.xlsx'), 'spreadsheet');
    expect(workflowInputKindForFilePath(file.path), 'audio');
    expect(vars['media_url'], 'https://cdn.example.com/voice.m4a');
    expect(vars['audio_url'], 'https://cdn.example.com/voice.m4a');
    expect(
      vars['transcription_source_url'],
      'https://cdn.example.com/voice.m4a',
    );
    expect(vars['file_name'], 'voice memo.m4a');
    expect(vars['file_extension'], 'm4a');
    expect(
      renderWorkflowTemplate('{attachment_url}::{file_name_encoded}', '', vars),
      'https://cdn.example.com/voice.m4a::voice%20memo.m4a',
    );
    expect(
      renderWorkflowEndpoint(
        'https://api.example.com/transcribe/{attachment_url}',
        '',
        vars,
      ),
      'https://api.example.com/transcribe/https%3A%2F%2Fcdn.example.com%2Fvoice.m4a',
    );
    final videoVars = workflowFileVariables(
      file: File('/tmp/movie.mp4'),
      attachmentUrl: 'https://cdn.example.com/movie.mp4',
      inputKind: 'video',
    );
    expect(videoVars['video_url'], 'https://cdn.example.com/movie.mp4');
    expect(
      videoVars['transcription_source_url'],
      'https://cdn.example.com/movie.mp4',
    );
    final imageVars = workflowAttachmentVariables(
      attachmentUrl: 'https://cdn.example.com/covers/a.jpg',
      inputKind: 'image',
    );
    expect(imageVars['image_url'], 'https://cdn.example.com/covers/a.jpg');
    expect(imageVars['file_name'], 'a.jpg');
    expect(imageVars['file_extension'], 'jpg');
  });

  test('imported media extraction toggles are type-specific', () {
    bool enabled(
      String kind, {
      bool master = true,
      bool images = true,
      bool audio = true,
      bool video = true,
      bool documents = true,
    }) {
      return shouldAutoExtractImportedKind(
        inputKind: kind,
        master: master,
        images: images,
        audio: audio,
        video: video,
        documents: documents,
      );
    }

    expect(enabled('image', master: false), isFalse);
    expect(enabled('image', images: false), isFalse);
    expect(enabled('audio', audio: false), isFalse);
    expect(enabled('video', video: false), isFalse);
    expect(enabled('pdf', documents: false), isFalse);
    expect(enabled('document', documents: false), isFalse);
    expect(enabled('spreadsheet', documents: false), isFalse);
    expect(enabled('file', documents: false), isFalse);
    expect(enabled('image'), isTrue);
    expect(enabled('audio'), isTrue);
    expect(enabled('video'), isTrue);
    expect(enabled('pdf'), isTrue);
  });

  test('inferApiWorkflowDraft detects media transcription workflows', () {
    final draft = inferApiWorkflowDraft(
      name: '音频转写',
      endpoint: 'https://api.example.com/transcribe',
      source: '''
Audio transcription API
POST /transcribe
Body: {"file":"{attachment_url}"}
Response: {"success":true,"data":{"text":"逐字稿","title":"会议录音"}}
''',
    );

    expect(draft.inputKinds, contains('audio'));
    expect(draft.method, 'POST');
    expect(draft.fields['content'], isNotEmpty);
  });

  test('AI workflow draft parser merges model JSON with local fallback', () {
    const fallback = ApiWorkflowDraft(
      name: '本地初稿',
      method: 'GET',
      endpoint: 'https://api.example.com/local',
      successRule: 'code == 200',
      fields: {'title': 'title'},
      notes: 'local',
    );

    final draft = parseAiWorkflowDraft(
      fallback: fallback,
      content: '''
```json
{
  "workflow": {
    "name": "图片 OCR",
    "method": "POST",
    "endpoint": "https://api.example.com/ocr",
    "success_rule": "success == true",
    "headers": {"Authorization": "Bearer {api_key}"},
    "body_template": "{\\"file\\":\\"{attachment_url}\\"}",
    "input_kinds": ["image"],
    "fields": {
      "title": "data.title",
      "content": "data.markdown",
      "images": "data.assets[].url"
    },
    "notes": "AI generated"
  }
}
```
''',
    );

    expect(draft.name, '图片 OCR');
    expect(draft.method, 'POST');
    expect(draft.endpoint, 'https://api.example.com/ocr');
    expect(draft.successRule, 'success == true');
    expect(draft.headers['Authorization'], 'Bearer {api_key}');
    expect(draft.inputKinds, {'image'});
    expect(draft.fields['content'], 'data.markdown');
    expect(draft.fields['images'], 'data.assets[].url');
  });

  test('AI workflow parser persists recommended body template blocks', () {
    const fallback = ApiWorkflowDraft(
      name: '本地初稿',
      method: 'GET',
      endpoint: 'https://api.example.com/local',
      successRule: 'HTTP 2xx',
      fields: {'title': 'title'},
      notes: '',
    );

    final draft = parseAiWorkflowDraft(
      fallback: fallback,
      content: '''
{
  "name": "图文剪藏",
  "fields": {
    "title": "data.title",
    "content": "data.content",
    "images": "data.images[].url",
    "source_url": "data.url"
  },
  "body_template_blocks": [
    {"field": "title", "render_mode": "paragraph"},
    {"field": "content", "render_mode": "markdown"},
    {"field": "image", "render_mode": "links"},
    {"field": "source_url", "render_mode": "links"}
  ]
}
''',
    );

    expect(workflowBodyTemplateSource(draft.notes), 'ai');
    expect(parseWorkflowBodyTemplateFields(draft.notes), [
      'title',
      'content',
      'images',
      'source_url',
    ]);
    expect(parseWorkflowBodyTemplateRenderModes(draft.notes), {
      'title': 'paragraph',
      'content': 'markdown',
      'images': 'links',
      'source_url': 'links',
    });

    final body = workflowMarkdownBodyFromMapped(draft, {
      'title': '标题',
      'content': '正文',
      'source_url': 'https://example.com/a',
      'attachments': ['https://cdn.example.com/a.jpg'],
    });

    expect(body, contains('# 标题'));
    expect(body, contains('正文'));
    expect(body, contains('- [图片](https://cdn.example.com/a.jpg)'));
    expect(body, isNot(contains('![](https://cdn.example.com/a.jpg)')));
    expect(body, contains('[原文链接](https://example.com/a)'));
  });

  test('AI workflow parser accepts list-style fields and attachment kind', () {
    const fallback = ApiWorkflowDraft(
      name: 'fallback',
      method: 'GET',
      endpoint: 'https://api.example.com/local',
      successRule: 'HTTP 2xx && title/content 字段存在',
      fields: {'title': 'title'},
      notes: '',
    );
    final draft = parseAiWorkflowDraft(
      fallback: fallback,
      content: '''
{
  "name": "转写",
  "method": "POST",
  "input_kinds": ["attachment"],
  "fields": [
    {"name": "title", "path": "data.title"},
    {"name": "text", "path": "data.text"}
  ]
}
''',
    );

    expect(draft.inputKinds, {'file'});
    expect(draft.fields['title'], 'data.title');
    expect(draft.fields['content'], 'data.text');
  });

  test(
    'AI workflow parser coerces provider steps output into OCR workflow',
    () {
      const fallback = ApiWorkflowDraft(
        name: '本地图片 OCR',
        method: 'GET',
        endpoint: '',
        successRule: 'HTTP 2xx && title/content 字段存在',
        fields: {},
        notes: '',
        inputKinds: {'image'},
        primaryType: 'image_to_text',
        enabled: false,
      );

      final draft = parseAiWorkflowDraft(
        fallback: fallback,
        content: '''
{
  "steps": [
    {
      "id": "ocr_step",
      "name": "OCR via OpenAI",
      "input": {
        "model": "step-3.7-flash",
        "messages": [
          {
            "role": "user",
            "content": [
              {"type": "text", "text": "请识别图片中的文字，只输出文字。"},
              {"type": "image_url", "image_url": {"url": "{{image_url}}"}}
            ]
          }
        ]
      },
      "output": {"text": "{{choices[0].message.content}}"},
      "endpoint": "https://gateway.example.com/v1/chat/completions",
      "headers": {
        "Authorization": "Bearer {{api_key}}",
        "Content-Type": "application/json"
      },
      "disabled": true
    }
  ],
  "variables": {
    "image_url": {"type": "string"},
    "api_key": {"type": "secret"}
  }
}
''',
      );

      expect(draft.primaryType, 'image_to_text');
      expect(draft.inputKinds, {'image'});
      expect(
        draft.endpoint,
        'https://gateway.example.com/v1/chat/completions',
      );
      expect(draft.method, 'POST');
      expect(draft.headers['Authorization'], 'Bearer {api_key}');
      expect(draft.fields['content'], 'choices[].message.content');
      expect(draft.parameterRoles['headers.Authorization'], 'credential');
      expect(draft.parameterRoles['body.image_url'], 'input_object');
      expect(parseWorkflowBodyTemplateFields(draft.notes), contains('content'));

      final body = workflowRequestBody(
        draft,
        'https://cdn.example.com/ocr.png',
        workflowInputVariables(
          input: 'https://cdn.example.com/ocr.png',
          inputKind: 'image',
        ),
      );
      expect(body, contains('"model":"step-3.7-flash"'));
      expect(body, contains('"type":"image_url"'));
      expect(body, contains('"url":"https://cdn.example.com/ocr.png"'));
    },
  );

  test(
    'AI workflow parser coerces n8n-style nodes output into mdAll draft',
    () {
      const fallback = ApiWorkflowDraft(
        name: '本地图片 OCR',
        method: 'GET',
        endpoint: '',
        successRule: 'HTTP 2xx && title/content 字段存在',
        fields: {},
        notes: '',
        inputKinds: {'image'},
        primaryType: 'image_to_text',
        enabled: false,
      );

      final draft = parseAiWorkflowDraft(
        fallback: fallback,
        content: '''
{
  "name": "图片转文字-OCR",
  "nodes": [
    {"id": "input", "type": "input"},
    {
      "id": "http_request",
      "type": "http_request",
      "data": {
        "method": "POST",
        "url": "https://gateway.example.com/v1/chat/completions",
        "headerParameters": {
          "Authorization": "Bearer {{\$credentials.apiKey}}",
          "Content-Type": "application/json"
        },
        "bodyParameters": {
          "model": "step-3.7-flash",
          "messages": [
            {
              "role": "user",
              "content": [
                {"type": "text", "text": "请识别图片中的文字，只输出文字。"},
                {"type": "image_url", "image_url": {"url": "{{\$node.input.data.image_url}}"}}
              ]
            }
          ]
        }
      }
    },
    {
      "id": "output",
      "type": "output",
      "data": {
        "expression": "{{\$node.http_request.json.choices[0].message.content}}"
      }
    }
  ],
  "edges": []
}
''',
      );

      expect(draft.name, '图片转文字-OCR');
      expect(draft.primaryType, 'image_to_text');
      expect(draft.fields['content'], 'choices[].message.content');
      expect(draft.headers['Authorization'], 'Bearer {api_key}');
      expect(workflowRequestParameters(draft).keys, contains('body.image_url'));
      expect(draft.parameterRoles['body.image_url'], 'input_object');
    },
  );

  test('AI workflow parser coerces generic OpenAI OCR object', () {
    const fallback = ApiWorkflowDraft(
      name: '本地图片 OCR',
      method: 'GET',
      endpoint: '',
      successRule: 'HTTP 2xx && title/content 字段存在',
      fields: {},
      notes: '',
      inputKinds: {'image'},
      primaryType: 'image_to_text',
      enabled: false,
    );

    final draft = parseAiWorkflowDraft(
      fallback: fallback,
      content: '''
{
  "name": "图片转文字",
  "description": "调用多模态模型识别图片中的文字",
  "endpoint": "https://gateway.example.com/v1/chat/completions",
  "method": "POST",
  "headers": {
    "Authorization": "Bearer {{api_key}}",
    "Content-Type": "application/json"
  },
  "body": {
    "model": "step-3.7-flash",
    "messages": [
      {
        "role": "user",
        "content": [
          {"type": "text", "text": "请识别图片中的文字，只输出文字。"},
          {"type": "image_url", "image_url": {"url": "{{image_url}}"}}
        ]
      }
    ]
  },
  "response": {"path": "choices[0].message.content", "output": "ocr_text"},
  "inputs": [{"name": "image_url", "type": "string"}],
  "outputs": [{"name": "ocr_text", "type": "string"}],
  "enabled": false
}
''',
    );

    expect(draft.method, 'POST');
    expect(draft.bodyTemplate, contains('{image_url}'));
    expect(draft.fields['content'], 'choices[].message.content');
    expect(draft.responseRoles['content'], 'content');
    expect(draft.enabled, isFalse);
    expect(draft.testPassed, isFalse);
  });

  test('AI workflow parser accepts real provider OCR draft shape', () {
    const fallback = ApiWorkflowDraft(
      name: '本地图片 OCR',
      method: 'GET',
      endpoint: '',
      successRule: 'HTTP 2xx && title/content 字段存在',
      fields: {},
      notes: '',
      inputKinds: {'image'},
      primaryType: 'image_to_text',
      enabled: false,
    );

    final draft = parseAiWorkflowDraft(
      fallback: fallback,
      content: '''
{
  "name": "图片转文字 (OpenAI 多模态)",
  "primary_type": "image_to_text",
  "method": "POST",
  "endpoint": "https://gateway.example.com/v1/chat/completions",
  "success_rule": "choices[0].message.content",
  "headers": {
    "Content-Type": "application/json",
    "Authorization": "Bearer fixture-token-4233"
  },
  "query_params": {},
  "body_template": "{\\"model\\":\\"step-3.7-flash\\",\\"messages\\":[{\\"role\\":\\"user\\",\\"content\\":[{\\"type\\":\\"text\\",\\"text\\":\\"请识别图片文字，只输出文字。\\"},{\\"type\\":\\"image_url\\",\\"image_url\\":{\\"url\\":\\"{image_url}\\"}}]}]}",
  "timeout_seconds": 60,
  "retry_count": 0,
  "input_kinds": ["image_url"],
  "fields": [
    {
      "name": "image_url",
      "type": "string",
      "description": "图片URL"
    }
  ],
  "parameter_roles": {},
  "parameter_options": {},
  "response_roles": {
    "text": "choices[].message.content"
  },
  "body_template_blocks": [],
  "notes": "基于OpenAI兼容API的多模态OCR工作流，使用step-3.7-flash模型。",
  "enabled": false,
  "test_passed": false
}
''',
    );

    expect(draft.inputKinds, {'image'});
    expect(draft.fields['content'], 'choices[].message.content');
    expect(draft.responseRoles['content'], 'content');
    expect(draft.parameterRoles['headers.Authorization'], 'credential');
    expect(draft.parameterRoles['body.image_url'], 'input_object');
    expect(parseWorkflowBodyTemplateFields(draft.notes), contains('content'));
  });

  test('chatCompletionMessageContent extracts assistant text', () {
    expect(
      chatCompletionMessageContent({
        'choices': [
          {
            'message': {'content': '{"ok":true}'},
          },
        ],
      }),
      '{"ok":true}',
    );
    expect(chatCompletionMessageContent({'choices': []}), isNull);
  });

  test('buildWorkflowDraftAiPrompt carries local draft and placeholders', () {
    final local = inferApiWorkflowDraft(
      name: '转写 API',
      endpoint: 'https://api.example.com/transcribe',
      source: '{"success":true,"data":{"text":"hello"}}',
    );
    final prompt = buildWorkflowDraftAiPrompt(
      source: 'POST /transcribe body file={attachment_url}',
      localDraft: local,
    );

    expect(
      prompt,
      contains('"endpoint": "https://api.example.com/transcribe"'),
    );
    expect(prompt, contains('{attachment_url}'));
    expect(prompt, contains('{video_url}'));
    expect(prompt, contains('{transcription_source_url}'));
    expect(prompt, contains('input_kinds'));
  });

  test('workflow draft AI request prefers structured JSON schema output', () {
    final body = buildWorkflowDraftAiRequestBody(
      model: 'step-3.7-flash',
      userPrompt: '生成小红书链接抓取 API 工作流',
      responseFormatMode: AiWorkflowResponseFormatMode.jsonSchema,
    );

    expect(body['model'], 'step-3.7-flash');
    expect(body['temperature'], 0.1);
    expect(body['messages'], isA<List>());
    final responseFormat = body['response_format'] as Map<String, dynamic>;
    expect(responseFormat['type'], 'json_schema');
    final jsonSchema = responseFormat['json_schema'] as Map<String, dynamic>;
    expect(jsonSchema['strict'], isTrue);
    expect(jsonSchema['name'], 'mdall_api_workflow');
    final schema = jsonSchema['schema'] as Map<String, dynamic>;
    expect(schema['additionalProperties'], isFalse);
    expect(schema['required'], contains('parameter_roles'));
    expect(schema['required'], contains('response_roles'));
    expect(schema['required'], contains('body_template_blocks'));
    final properties = schema['properties'] as Map<String, dynamic>;
    expect(properties['primary_type'].toString(), contains('link_capture'));
    expect(
      properties['parameter_roles'].toString(),
      contains('runtime_choice'),
    );
    expect(properties['response_roles'].toString(), contains('published_at'));
  });

  test('workflow draft AI request can downgrade response format modes', () {
    final jsonObject = buildWorkflowDraftAiRequestBody(
      model: 'fallback-model',
      userPrompt: '用 JSON 生成',
      responseFormatMode: AiWorkflowResponseFormatMode.jsonObject,
    );
    expect(jsonObject['response_format'], {'type': 'json_object'});

    final plainText = buildWorkflowDraftAiRequestBody(
      model: 'fallback-model',
      userPrompt: '普通文本生成',
      responseFormatMode: AiWorkflowResponseFormatMode.plainText,
    );
    expect(plainText.containsKey('response_format'), isFalse);
  });

  test('WorkflowRunDiagnostic serializes useful debug context', () {
    final diagnostic = WorkflowRunDiagnostic(
      workflowName: '小红书工作流',
      ok: false,
      stage: '成功规则',
      message: '返回 JSON 未满足 code == 200',
      statusCode: 200,
      mappedFields: const {'title': '标题'},
      createdAt: DateTime.parse('2026-06-22T03:10:00Z'),
    );

    final json = diagnostic.toJson();

    expect(json['workflow_name'], '小红书工作流');
    expect(json['ok'], isFalse);
    expect(json['stage'], '成功规则');
    expect(json['status_code'], 200);
    expect(json['mapped_fields'], {'title': '标题'});

    final restored = WorkflowRunDiagnostic.fromJson(json);

    expect(restored.workflowName, '小红书工作流');
    expect(restored.ok, isFalse);
    expect(restored.stage, '成功规则');
    expect(restored.mappedFields['title'], '标题');
  });

  test('workflow debug prompt and local advice explain common failures', () {
    final diagnostics = [
      WorkflowRunDiagnostic(
        workflowName: '失败工作流',
        ok: false,
        stage: '异常',
        message: 'SocketException: Connection refused',
        createdAt: DateTime.parse('2026-06-22T03:20:00Z'),
      ),
      WorkflowRunDiagnostic(
        workflowName: '字段工作流',
        ok: false,
        stage: '字段映射',
        message: '成功返回但没有抽到标题或正文',
        createdAt: DateTime.parse('2026-06-22T03:21:00Z'),
      ),
    ];

    final prompt = buildWorkflowDebugPrompt(diagnostics);
    final advice = localWorkflowDebugAdvice(diagnostics);

    expect(prompt, contains('失败工作流'));
    expect(prompt, contains('Connection refused'));
    expect(advice, contains('端口'));
    expect(advice, contains('服务没启动'));
  });

  test('built-in template diagnostics use workflow debug advice', () {
    final diagnostics = [
      WorkflowRunDiagnostic(
        workflowName: '小红书笔记提取',
        ok: false,
        stage: '内置模板/成功规则',
        message: '未满足 response.code == 200',
        statusCode: 200,
        createdAt: DateTime.parse('2026-06-22T03:30:00Z'),
      ),
    ];

    final advice = localWorkflowDebugAdvice(diagnostics);

    expect(advice, contains('成功规则没有命中'));
    expect(advice, contains('真实返回'));
  });

  test('built-in template capture failures are diagnosed and fall back', () {
    final source = File('lib/main.dart').readAsStringSync();
    final method = RegExp(
      r'Future<Map<String, dynamic>\?> _callBuiltInTemplate[\s\S]*?ApiTemplate\? _builtInTemplateForUrl',
    ).firstMatch(source)!.group(0)!;

    expect(method, contains('_templateDiagnostic'));
    expect(method, contains('_recordWorkflowDiagnostics'));
    expect(method, contains('return null;'));
    expect(method, isNot(contains('throw Exception')));
  });

  test('filterCaptureItems searches title tags source and markdown', () {
    final now = DateTime(2026, 6, 22);
    final items = [
      CaptureItem(
        id: '1',
        title: '小红书咖啡笔记',
        source: 'xiaohongshu',
        summary: '上海咖啡馆清单',
        markdown: '# 小红书咖啡笔记\n\n拿铁和手冲',
        tags: const ['咖啡', '生活'],
        attachments: const ['https://cdn.example.com/coffee.jpg'],
        path: '/vault/coffee.md',
        createdAt: now,
      ),
      CaptureItem(
        id: '2',
        title: '会议录音',
        source: 'audio_recording',
        summary: '产品路线讨论',
        markdown: '# 会议录音\n\nAPI 工作流计划',
        tags: const ['会议', 'AI'],
        attachments: const [
          'Documents/%E4%B8%AD%E6%96%87%20%E6%8A%A5%E5%91%8A.pdf',
        ],
        path: '/vault/meeting.md',
        createdAt: now,
      ),
    ];

    expect(filterCaptureItems(items, '咖啡'), [items.first]);
    expect(filterCaptureItems(items, 'audio API'), [items.last]);
    expect(filterCaptureItems(items, '中文 报告'), [items.last]);
    expect(filterCaptureItems(items, 'pdf'), [items.last]);
    expect(filterCaptureItems(items, '不存在'), isEmpty);
    expect(filterCaptureItems(items, ''), items);
  });

  test(
    'filterCaptureItems applies status source folder tag and today filters',
    () {
      final today = DateTime.now();
      final oldDay = today.subtract(const Duration(days: 2));
      final items = [
        CaptureItem(
          id: '1',
          title: '小红书咖啡笔记',
          source: '小红书',
          summary: '上海咖啡馆清单',
          markdown: '# 小红书咖啡笔记\n\n拿铁和手冲',
          tags: const ['咖啡', '剪藏'],
          attachments: const ['https://cdn.example.com/coffee.jpg'],
          path: '/vault/Clippings/Xiaohongshu/coffee.md',
          createdAt: today,
          status: '已保存',
        ),
        CaptureItem(
          id: '2',
          title: '会议录音',
          source: 'audio_recording',
          summary: '产品路线讨论',
          markdown: '# 会议录音\n\nAPI 工作流计划',
          tags: const ['会议', '星标'],
          attachments: const ['Audio/meeting.m4a'],
          path: '/vault/Audio/meeting.md',
          createdAt: oldDay,
          status: '处理中',
        ),
        CaptureItem(
          id: '3',
          title: '公众号文章',
          source: '微信',
          summary: '招生通知',
          markdown: '# 公众号文章\nfolder: Clippings\n',
          tags: const ['教育'],
          attachments: const [],
          path: '/vault/Clippings/WeChat/post.md',
          createdAt: today,
          status: '待确认',
        ),
      ];

      expect(
        filterCaptureItems(
          items,
          '',
          filter: const InboxFilter(status: InboxStatusFilter.saved),
        ),
        [items[0]],
      );
      expect(
        filterCaptureItems(
          items,
          '',
          filter: const InboxFilter(status: InboxStatusFilter.processing),
        ),
        [items[1]],
      );
      expect(
        filterCaptureItems(items, '', filter: const InboxFilter(source: '微信')),
        [items[2]],
      );
      expect(
        filterCaptureItems(
          items,
          '',
          filter: const InboxFilter(folder: 'Audio'),
        ),
        [items[1]],
      );
      expect(
        filterCaptureItems(items, '', filter: const InboxFilter(tag: '剪藏')),
        [items[0]],
      );
      expect(
        filterCaptureItems(
          items,
          '',
          filter: const InboxFilter(todayOnly: true),
        ),
        [items[0], items[2]],
      );
      expect(
        filterCaptureItems(
          items,
          '咖啡',
          filter: const InboxFilter(source: '小红书'),
        ),
        [items[0]],
      );
    },
  );

  test('selectedCaptureItem preserves edited note after list reload', () {
    final now = DateTime(2026, 6, 22);
    final latest = CaptureItem(
      id: 'latest',
      title: '最新笔记',
      source: 'manual',
      summary: '最新',
      markdown: '# 最新笔记',
      tags: const [],
      attachments: const [],
      path: '/vault/latest.md',
      createdAt: now,
    );
    final editedOlder = CaptureItem(
      id: 'older',
      title: '正在编辑的旧笔记',
      source: 'manual',
      summary: '旧笔记',
      markdown: '# 正在编辑的旧笔记',
      tags: const [],
      attachments: const [],
      path: '/vault/older.md',
      createdAt: now.subtract(const Duration(days: 1)),
    );
    final items = [latest, editedOlder];

    expect(selectedCaptureItem(items, '/vault/older.md'), editedOlder);
    expect(selectedCaptureItem(items, '/vault/missing.md'), latest);
    expect(selectedCaptureItem(items, null), latest);
  });

  test('saveMarkdown reloads the vault with the saved file selected', () {
    final appSource = File('lib/main.dart').readAsStringSync();

    expect(appSource, contains('await _loadNotes(preferredPath: file.path);'));
  });

  test('createVaultBackupArchive zips vault files and skips backups', () async {
    final dir = await Directory.systemTemp.createTemp('mdall-vault-');
    addTearDown(() => dir.delete(recursive: true));
    await Directory('${dir.path}/Inbox').create(recursive: true);
    await Directory('${dir.path}/Attachments').create(recursive: true);
    await Directory('${dir.path}/Attachments/.thumbs').create(recursive: true);
    await Directory('${dir.path}/Backups').create(recursive: true);
    await File('${dir.path}/Inbox/note.md').writeAsString('# Note');
    await File('${dir.path}/Inbox/.DS_Store').writeAsString('skip me');
    await File('${dir.path}/Attachments/a.txt').writeAsString('asset');
    await File(
      '${dir.path}/Attachments/.thumbs/cache',
    ).writeAsString('skip me');
    await File('${dir.path}/Backups/old.zip').writeAsString('skip me');

    final bytes = await createVaultBackupArchive(dir);
    final archive = ZipDecoder().decodeBytes(bytes);
    final names = archive.files.map((file) => file.name).toSet();

    expect(names, contains('Inbox/note.md'));
    expect(names, contains('Attachments/a.txt'));
    expect(names, isNot(contains('Backups/old.zip')));
    expect(names, isNot(contains('Inbox/.DS_Store')));
    expect(names, isNot(contains('Attachments/.thumbs/cache')));
  });

  test(
    'restoreVaultBackupArchive restores safely and skips unsafe paths',
    () async {
      final dir = await Directory.systemTemp.createTemp('mdall-restore-');
      addTearDown(() => dir.delete(recursive: true));
      final archive = Archive()
        ..addFile(ArchiveFile('Inbox/restored.md', 8, '# Restore'.codeUnits))
        ..addFile(ArchiveFile('Backups/old.zip', 4, 'skip'.codeUnits))
        ..addFile(ArchiveFile('Inbox/.DS_Store', 4, 'skip'.codeUnits))
        ..addFile(ArchiveFile('Attachments/.thumbs/cache', 4, 'skip'.codeUnits))
        ..addFile(ArchiveFile('../evil.md', 4, 'evil'.codeUnits));
      final bytes = ZipEncoder().encode(archive);

      final count = await restoreVaultBackupArchive(dir, bytes);

      expect(count, 1);
      expect(
        await File('${dir.path}/Inbox/restored.md').readAsString(),
        '# Restore',
      );
      expect(File('${dir.path}/Backups/old.zip').existsSync(), isFalse);
      expect(File('${dir.path}/Inbox/.DS_Store').existsSync(), isFalse);
      expect(
        File('${dir.path}/Attachments/.thumbs/cache').existsSync(),
        isFalse,
      );
      expect(File('${dir.parent.path}/evil.md').existsSync(), isFalse);
    },
  );

  test('shouldIncludeVaultBackupPath rejects unsafe and hidden entries', () {
    expect(shouldIncludeVaultBackupPath('Inbox/note.md'), isTrue);
    expect(shouldIncludeVaultBackupPath('Backups/old.zip'), isFalse);
    expect(shouldIncludeVaultBackupPath('Inbox/.DS_Store'), isFalse);
    expect(shouldIncludeVaultBackupPath('Attachments/.thumbs/cache'), isFalse);
    expect(shouldIncludeVaultBackupPath('../evil.md'), isFalse);
    expect(shouldIncludeVaultBackupPath('/tmp/evil.md'), isFalse);
  });

  test('createLocalVaultBackupFile writes timestamped backup zip', () async {
    final dir = await Directory.systemTemp.createTemp('mdall-local-backup-');
    addTearDown(() => dir.delete(recursive: true));
    await Directory('${dir.path}/Inbox').create(recursive: true);
    await File('${dir.path}/Inbox/note.md').writeAsString('# Note');

    final file = await createLocalVaultBackupFile(
      dir,
      now: DateTime(2026, 1, 2, 3, 4, 5),
    );
    final second = await createLocalVaultBackupFile(
      dir,
      now: DateTime(2026, 1, 2, 3, 4, 5),
    );

    expect(file.path, endsWith('Backups/mdAll-vault-20260102-030405.zip'));
    expect(second.path, endsWith('Backups/mdAll-vault-20260102-030405-2.zip'));
    expect(file.existsSync(), isTrue);
    expect(second.existsSync(), isTrue);
    final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
    expect(archive.files.map((item) => item.name), contains('Inbox/note.md'));
  });

  test('latestVaultBackupSummary reports newest backup file', () async {
    final dir = await Directory.systemTemp.createTemp('mdall-backup-summary-');
    addTearDown(() => dir.delete(recursive: true));

    expect(latestVaultBackupSummary(dir), '尚未生成备份');

    final backupDir = Directory('${dir.path}/Backups');
    await backupDir.create(recursive: true);
    final oldFile = File('${backupDir.path}/old.zip');
    await oldFile.writeAsString('old');
    await oldFile.setLastModified(DateTime(2026, 1, 1, 8));
    final ignored = File('${backupDir.path}/latest.txt');
    await ignored.writeAsString('not a backup');
    await ignored.setLastModified(DateTime(2026, 1, 3, 10));
    final latestFile = File('${backupDir.path}/latest.zip');
    await latestFile.writeAsBytes(List.filled(2048, 1));
    await latestFile.setLastModified(DateTime(2026, 1, 2, 9, 30));

    final summary = latestVaultBackupSummary(dir);

    expect(latestVaultBackupFile(dir)?.path, latestFile.path);
    expect(summary, contains('最近备份：latest.zip'));
    expect(summary, contains('2.0 KB'));
    expect(summary, contains('01-02 09:30'));
  });

  test('isHttpBackupUrl accepts only http backup links', () {
    expect(
      isHttpBackupUrl('https://downloads.example.com/mdall/backups/a.zip'),
      isTrue,
    );
    expect(isHttpBackupUrl('http://localhost/backup.zip'), isTrue);
    expect(isHttpBackupUrl('file:///tmp/backup.zip'), isFalse);
    expect(isHttpBackupUrl('not a url'), isFalse);
    expect(isHttpBackupUrl(''), isFalse);
  });

  test('preferredBackupImportUrl only uses saved remote backup links', () {
    expect(
      preferredBackupImportUrl(
        'https://downloads.example.com/mdall/backups/a.zip',
      ),
      'https://downloads.example.com/mdall/backups/a.zip',
    );
    expect(preferredBackupImportUrl('file:///tmp/a.zip'), isEmpty);
    expect(preferredBackupImportUrl(null), isEmpty);
  });

  test('S3 provider notices explain missing config and upload result', () {
    final missing = missingS3ConfigFields(
      endpoint: '',
      bucket: 'demo-bucket',
      accessKey: '',
      secretKey: 'secret',
    );

    expect(missing, ['Endpoint', 'Access Key']);
    expect(
      s3ConfigReady(
        endpoint: 'https://s3.example.com',
        bucket: 'demo-bucket',
        accessKey: 'key',
        secretKey: 'secret',
      ),
      isTrue,
    );
    expect(s3LocalFallbackNotice(missing), contains('本地 Vault'));
    expect(
      s3RemoteSuccessNotice('https://downloads.example.com/mdall/a.md'),
      allOf(contains('上传测试成功'), contains('远程链接已复制')),
    );
    expect(
      s3RemoteFailureNotice(Exception('403')),
      allOf(contains('测试未通过'), contains('本地 Vault')),
    );
  });

  test('s3ObjectName separates backups from normal attachments', () {
    expect(
      s3ObjectName(
        folder: 'mdall/backups',
        fileName: 'mdAll-vault.zip',
        id: 'fixed',
        now: DateTime(2026, 1, 2),
      ),
      'mdall/backups/2026/01/02/fixed-mdAll-vault.zip',
    );
    expect(
      s3ObjectName(
        folder: '',
        fileName: 'image.png',
        id: 'asset',
        now: DateTime(2026, 1, 2),
      ),
      'mdall/2026/01/02/asset-image.png',
    );
  });

  test(
    'inbox action surface exposes context menu and Android swipe actions',
    () {
      final source = File('lib/main.dart').readAsStringSync();
      final surface = RegExp(
        r'class _InboxActionSurface[\s\S]*?class _SwipeActionBackground',
      ).firstMatch(source)!.group(0)!;

      expect(surface, contains('onSecondaryTapDown'));
      expect(surface, contains('onLongPressStart'));
      expect(surface, contains('showMenu<InboxNoteAction>'));
      expect(surface, contains('Dismissible'));
      expect(surface, contains('DismissDirection.horizontal'));
      expect(surface, contains('InboxNoteAction.archive'));
      expect(surface, contains('InboxNoteAction.delete'));
      expect(source, contains('class _InboxBulkActionBar'));
      expect(source, contains('updateInboxSelection'));
      expect(source, contains('inboxSelectionIntentFromPressedKeys'));
      expect(source, contains('_inboxMultiSelectMode'));
      expect(source, contains('case InboxNoteAction.multiSelect'));
    },
  );

  test('editor markdown images expose viewer and OCR actions', () {
    final source = File('lib/main.dart').readAsStringSync();
    final imageSurface = RegExp(
      r'class _MarkdownImageActionSurface[\s\S]*?class _ImageActionMenuRow',
    ).firstMatch(source)!.group(0)!;

    expect(source, contains('imageBuilder: (uri, title, alt)'));
    expect(source, contains('onOcrImage: onOcrImage'));
    expect(imageSurface, contains('onSecondaryTapDown'));
    expect(imageSurface, contains('onLongPressStart'));
    expect(imageSurface, contains('showMenu<_MarkdownImageAction>'));
    expect(imageSurface, contains('InteractiveViewer'));
    expect(imageSurface, contains('复制图片链接'));
    expect(imageSurface, contains('识别文字'));
    expect(imageSurface, contains('Clipboard.setData'));
    expect(source, isNot(contains('thumbnail: true')));
    expect(source, contains('_CompactNoteMetadataBar'));
    expect(source, isNot(contains('class _NoteMetadataCard')));
    expect(source, contains('parseMarkdownImage(markdown)'));
    expect(source, contains('class _MarkdownImageEditor'));
    expect(source, contains('labelText: \'图片说明\''));
    expect(source, contains('labelText: \'图片链接\''));
    expect(source, contains('onOcrImage: widget.onOcrImage'));
  });

  test('captured media text processing is queued after clipping save', () {
    final source = File('lib/main.dart').readAsStringSync();
    final method = RegExp(
      r'Future<void> _autoProcessCapturedMedia[\s\S]*?Future<void> _performMediaTextForNote',
    ).firstMatch(source)!.group(0)!;

    expect(source, contains('_autoProcessCapturedMedia('));
    expect(method, contains("attachmentKind(item) == 'image'"));
    expect(method, contains("attachmentKind(item) == 'audio'"));
    expect(method, contains("attachmentKind(item) == 'video'"));
    expect(method, contains('unawaited('));
    expect(method, contains('_runProcessingTask('));
    expect(method, contains("kind: 'media_text'"));
    expect(method, contains('_capturedMediaTextPolicy'));
    expect(method, contains('_confirmCapturedMediaTextProcessing'));
    expect(source, contains('CapturedMediaTextPolicy.ask'));
    expect(source, contains('CapturedMediaTextPolicy.linksOnly'));
    expect(source, contains('只保存附件'));
    expect(source, contains('开始转文字'));
    expect(source, contains('appendMediaTranscriptionResults'));
  });

  testWidgets('capture dock clicks invoke the matching actions', (
    tester,
  ) async {
    var recordCount = 0;
    var cameraCount = 0;
    var uploadCount = 0;
    var inputCount = 0;
    var clipboardCount = 0;
    var webCount = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: CaptureDock(
              isRecording: false,
              onRecord: () => recordCount += 1,
              onCamera: () => cameraCount += 1,
              onUpload: () => uploadCount += 1,
              onInput: () => inputCount += 1,
              onClipboard: () => clipboardCount += 1,
              onClipWeb: () => webCount += 1,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('录音'));
    await tester.tap(find.text('拍照'));
    await tester.tap(find.text('上传'));
    await tester.tap(find.text('输入'));
    await tester.tap(find.text('剪贴板'));
    await tester.tap(find.text('网页剪藏'));

    expect(recordCount, 1);
    expect(cameraCount, 1);
    expect(uploadCount, 1);
    expect(inputCount, 1);
    expect(clipboardCount, 1);
    expect(webCount, 1);
  });

  testWidgets('dock buttons expose hover tooltips and semantic labels', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: CaptureDock(
              isRecording: false,
              onRecord: () {},
              onCamera: () {},
              onUpload: () {},
              onInput: () {},
              onClipboard: () {},
              onClipWeb: () {},
            ),
          ),
        ),
      ),
    );

    final semanticsLabels = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .map((widget) => widget.properties.label)
        .toSet();
    expect(semanticsLabels, contains('录音'));
    expect(semanticsLabels, contains('拍照'));
    expect(find.byTooltip('剪贴板'), findsOneWidget);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('网页剪藏')));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('网页剪藏'), findsAtLeastNWidgets(2));

    await mouse.removePointer();
  });

  testWidgets('active recording dock button is selected and switches label', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: CaptureDock(
              isRecording: true,
              onRecord: () {},
              onCamera: () {},
              onUpload: () {},
              onInput: () {},
              onClipboard: () {},
              onClipWeb: () {},
            ),
          ),
        ),
      ),
    );

    expect(find.text('停止'), findsOneWidget);
    final stopSemantics = tester
        .widgetList<Semantics>(find.byType(Semantics))
        .where((widget) => widget.properties.label == '停止')
        .single;
    expect(stopSemantics.properties.selected, isTrue);
  });

  test('adaptive glass dock keeps icons centered while labels float', () {
    final source = File('lib/main.dart').readAsStringSync();
    final adaptiveDock = RegExp(
      r'class AdaptiveGlassCaptureDock[\s\S]*?class CaptureDock',
    ).firstMatch(source)!.group(0)!;
    final glassButton = RegExp(
      r'class _GlassDockButtonState[\s\S]*?class _GlassDockLabel',
    ).firstMatch(source)!.group(0)!;

    expect(adaptiveDock, contains('_GlassRoundButton('));
    expect(adaptiveDock, contains('widget.wide ? _wideDock() : _narrowDock()'));
    expect(adaptiveDock, contains('width: 108'));
    expect(
      adaptiveDock,
      contains('key: const ValueKey(\'narrow-dock-expanded\')'),
    );
    expect(glassButton, contains('AnimatedScale'));
    expect(glassButton, isNot(contains('Matrix4.translationValues')));
    expect(
      glassButton,
      contains('Align(alignment: Alignment.center, child: icon)'),
    );
    expect(glassButton, contains('Positioned(\n                  right: 8'));
    expect(glassButton, contains('bottom: 0'));
    expect(glassButton, contains('left: 4'));
    expect(glassButton, contains('right: 48'));
    expect(glassButton, contains('top: 7'));
    expect(glassButton, contains('right: 7'));
  });

  testWidgets('navigation button click invokes its action', (tester) async {
    var clicked = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 240,
            child: MdAllNavButton(
              icon: Icons.settings,
              label: '设置',
              active: false,
              onTap: () => clicked += 1,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('设置'));

    expect(clicked, 1);
  });

  testWidgets('hover feedback changes dock and navigation button appearance', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1200, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              SizedBox(
                width: 240,
                child: MdAllNavButton(
                  icon: Icons.schema,
                  label: 'API Studio',
                  active: false,
                  onTap: () {},
                ),
              ),
              const Spacer(),
              CaptureDock(
                isRecording: false,
                onRecord: () {},
                onCamera: () {},
                onUpload: () {},
                onInput: () {},
                onClipboard: () {},
                onClipWeb: () {},
              ),
            ],
          ),
        ),
      ),
    );

    AnimatedContainer containerForText(String text) {
      final context = tester.element(find.text(text).first);
      return context.findAncestorWidgetOfExactType<AnimatedContainer>()!;
    }

    final beforeDock = containerForText('输入');
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('输入').first));
    await _pumpInteractionFrames(tester);
    final hoveredDock = containerForText('输入');
    expect(hoveredDock.decoration, isNot(beforeDock.decoration));
    expect(hoveredDock.transform, isNot(beforeDock.transform));

    final beforeNav = containerForText('API Studio');
    await mouse.moveTo(tester.getCenter(find.text('API Studio').first));
    await _pumpInteractionFrames(tester);
    final hoveredNav = containerForText('API Studio');
    expect(hoveredNav.decoration, isNotNull);
    expect(hoveredNav.decoration, isNot(beforeNav.decoration));

    await mouse.removePointer();
  });
}
