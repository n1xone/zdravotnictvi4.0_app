import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

void main() {
  runApp(const NisAiAgentApp());
}

/// Root widget of the application.
class NisAiAgentApp extends StatelessWidget {
  const NisAiAgentApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NIS AI Agent',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0EA5A4),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF6F8FB),
        useMaterial3: true,
      ),
      home: const ChatPage(),
    );
  }
}

/// Main chat page with sidebar, chat area and input panel.
class ChatPage extends StatefulWidget {
  const ChatPage({super.key});

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final AudioRecorder _audioRecorder = AudioRecorder();
  final ImagePicker _imagePicker = ImagePicker();
  final ChatApiClient _apiClient = ChatApiClient();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  int _selectedChatIndex = -1;
  bool _isRecordingVoice = false;

  final List<ChatSession> _chats = [];

  ChatSession? get _currentChat {
    if (_selectedChatIndex < 0 || _selectedChatIndex >= _chats.length) {
      return null;
    }

    return _chats[_selectedChatIndex];
  }

  ChatSession _createChatSession({bool withWelcomeMessage = true}) {
    final chat = ChatSession(
      title: 'New chat',
      messages: withWelcomeMessage
          ? [
              ChatMessage(
                text: 'New chat started. How can I help you?',
                isUser: false,
              ),
            ]
          : [],
    );

    _chats.insert(0, chat);
    _selectedChatIndex = 0;
    return chat;
  }

  ChatSession _ensureCurrentChat() {
    return _currentChat ?? _createChatSession(withWelcomeMessage: false);
  }

  @override
  void initState() {
    super.initState();
    _loadChats();
  }

  Future<void> _loadChats() async {
    try {
      final chats = await _apiClient.fetchChats();
      if (!mounted) return;

      setState(() {
        _chats
          ..clear()
          ..addAll(chats);
        _selectedChatIndex = _chats.isEmpty ? -1 : 0;
      });
      _scrollToLatestMessage(jump: true);
    } catch (_) {
      // Backend can be offline during UI development; keep the local history empty.
    }
  }

  void _scrollToLatestMessage({bool jump = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;

      final bottom = _scrollController.position.maxScrollExtent;

      if (jump) {
        _scrollController.jumpTo(bottom);
      } else {
        _scrollController.animateTo(
          bottom,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      }

      _ensureScrolledToBottom();
    });
  }

  void _ensureScrolledToBottom({int attemptsLeft = 4}) {
    if (attemptsLeft <= 0) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;

      final bottom = _scrollController.position.maxScrollExtent;
      if ((_scrollController.offset - bottom).abs() >= 1) {
        _scrollController.jumpTo(bottom);
      }

      _ensureScrolledToBottom(attemptsLeft: attemptsLeft - 1);
    });
  }

  /// Sends a text message and adds a demo AI response.
  Future<void> _sendMessage() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    late ChatSession currentChat;

    setState(() {
      currentChat = _ensureCurrentChat();

      if (currentChat.title == 'New chat') {
        currentChat.title = text.length > 28
            ? '${text.substring(0, 28)}...'
            : text;
      }

      currentChat.messages.add(ChatMessage(text: text, isUser: true));
    });

    _controller.clear();
    _scrollToLatestMessage();
    await _sendMessageToApi(currentChat, text: text);
  }

  /// Creates a new empty chat session.
  Future<void> _createNewChat() async {
    late ChatSession chat;

    setState(() {
      chat = _createChatSession();
    });
    _scrollToLatestMessage();

    try {
      final apiChat = await _apiClient.createChat(title: chat.title);
      if (!mounted) return;

      setState(() {
        chat.id = apiChat.id;
      });
    } catch (_) {
      _showMessage('Backend is offline. Chat was created locally.');
    }
  }

  Future<void> _confirmDeleteChat(int index) async {
    if (index < 0 || index >= _chats.length) return;

    final chatTitle = _chats[index].title;
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Delete chat?'),
          content: Text('Are you sure you want to delete "$chatTitle"?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );

    if (shouldDelete != true || !mounted) return;

    await _deleteChat(index);
  }

  Future<void> _renameChat(int index) async {
    if (index < 0 || index >= _chats.length) return;

    final chat = _chats[index];
    final newTitle = await showDialog<String>(
      context: context,
      builder: (context) => RenameChatDialog(initialTitle: chat.title),
    );

    final normalizedTitle = newTitle?.trim();
    if (normalizedTitle == null || normalizedTitle.isEmpty) return;

    final previousTitle = chat.title;
    setState(() {
      chat.title = normalizedTitle.length > 42
          ? '${normalizedTitle.substring(0, 42)}...'
          : normalizedTitle;
    });

    final chatId = chat.id;
    if (chatId == null) return;

    try {
      final renamedChat = await _apiClient.renameChat(
        chatId: chatId,
        title: chat.title,
      );
      if (!mounted) return;

      setState(() {
        chat.title = renamedChat.title;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        chat.title = previousTitle;
      });
      _showMessage('Could not rename chat on backend.');
    }
  }

  /// Deletes one chat session from history.
  Future<void> _deleteChat(int index) async {
    if (index < 0 || index >= _chats.length) return;

    final chat = _chats[index];

    setState(() {
      final wasSelected = index == _selectedChatIndex;
      _chats.removeAt(index);

      if (_chats.isEmpty) {
        _selectedChatIndex = -1;
        return;
      }

      if (wasSelected) {
        _selectedChatIndex = index >= _chats.length ? _chats.length - 1 : index;
      } else if (index < _selectedChatIndex) {
        _selectedChatIndex -= 1;
      } else if (_selectedChatIndex >= _chats.length) {
        _selectedChatIndex = _chats.length - 1;
      }
    });
    _scrollToLatestMessage();

    final chatId = chat.id;
    if (chatId == null) return;

    try {
      await _apiClient.deleteChat(chatId);
    } catch (_) {
      _showMessage('Could not delete chat on backend.');
    }
  }

  Future<void> _pickAttachment() async {
    final pickedFile = await openFile(acceptedTypeGroups: const <XTypeGroup>[]);

    if (pickedFile == null) return;

    final bytes = await pickedFile.readAsBytes();
    _addAttachment(
      FileAttachment(
        name: pickedFile.name,
        bytes: bytes,
        size: bytes.length,
        type: _attachmentTypeForFile(pickedFile),
        contentType: pickedFile.mimeType,
      ),
    );
  }

  AttachmentType _attachmentTypeForFile(XFile file) {
    final mimeType = file.mimeType?.toLowerCase();
    final name = file.name.toLowerCase();

    if (mimeType?.startsWith('image/') ?? false) {
      return AttachmentType.photo;
    }

    if (name.endsWith('.jpg') ||
        name.endsWith('.jpeg') ||
        name.endsWith('.png') ||
        name.endsWith('.gif') ||
        name.endsWith('.webp') ||
        name.endsWith('.bmp')) {
      return AttachmentType.photo;
    }

    return AttachmentType.file;
  }

  Future<void> _capturePhoto() async {
    try {
      final photo = await _imagePicker.pickImage(
        source: ImageSource.camera,
        imageQuality: 88,
      );

      if (photo == null) return;

      final bytes = await photo.readAsBytes();
      _addAttachment(
        FileAttachment(
          name: photo.name,
          bytes: bytes,
          size: bytes.length,
          type: AttachmentType.photo,
          contentType: photo.mimeType ?? 'image/jpeg',
        ),
      );
    } catch (_) {
      _showMessage(
        'Camera is not available on this device or permission was denied.',
      );
    }
  }

  Future<void> _toggleVoiceRecording() async {
    if (_isRecordingVoice) {
      await _stopVoiceRecording();
      return;
    }

    await _startVoiceRecording();
  }

  Future<void> _startVoiceRecording() async {
    try {
      final hasPermission = await _audioRecorder.hasPermission();
      if (!hasPermission) {
        _showMessage('Microphone permission was denied.');
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final path = '${tempDir.path}/voice_$timestamp.m4a';

      await _audioRecorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc),
        path: path,
      );

      setState(() {
        _isRecordingVoice = true;
      });
    } catch (_) {
      _showMessage('Voice recording is not available on this device.');
    }
  }

  Future<void> _stopVoiceRecording() async {
    try {
      final path = await _audioRecorder.stop();

      if (mounted) {
        setState(() {
          _isRecordingVoice = false;
        });
      }

      if (path == null) return;

      final voiceFile = XFile(path);
      final bytes = await voiceFile.readAsBytes();
      _addAttachment(
        FileAttachment(
          name: 'Voice message.m4a',
          bytes: bytes,
          size: bytes.length,
          type: AttachmentType.voice,
          contentType: 'audio/mp4',
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _isRecordingVoice = false;
        });
      }
      _showMessage('Could not finish voice recording.');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _addAttachment(FileAttachment attachment) {
    final attachmentName = switch (attachment.type) {
      AttachmentType.photo => 'photo',
      AttachmentType.voice => 'voice message',
      AttachmentType.file => 'file',
    };

    late ChatSession currentChat;

    setState(() {
      currentChat = _ensureCurrentChat();

      if (currentChat.title == 'New chat') {
        currentChat.title = attachment.name.length > 28
            ? '${attachment.name.substring(0, 28)}...'
            : attachment.name;
      }

      currentChat.messages.add(
        ChatMessage(
          text: attachment.name,
          isUser: true,
          attachment: attachment,
        ),
      );
    });
    _scrollToLatestMessage();
    _sendMessageToApi(
      currentChat,
      text: '',
      attachment: attachment,
      fallbackText:
          'Demo AI response: I received your $attachmentName: ${attachment.name}.',
    );
  }

  Future<void> _sendMessageToApi(
    ChatSession chat, {
    required String text,
    FileAttachment? attachment,
    String? fallbackText,
  }) async {
    try {
      if (chat.id == null) {
        final apiChat = await _apiClient.createChat(title: chat.title);
        chat.id = apiChat.id;
      }

      final chatId = chat.id;
      if (chatId == null) return;

      final response = await _apiClient.sendMessage(
        chatId: chatId,
        text: text,
        attachment: attachment,
      );

      if (!mounted) return;

      setState(() {
        chat.title = response.chat.title;
        chat.messages.add(response.assistantMessage);
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        chat.messages.add(
          ChatMessage(
            text: fallbackText ?? 'Demo AI response: "$text"',
            isUser: false,
          ),
        );
      });
      _showMessage('Backend is offline. Showing a local demo response.');
    }

    _scrollToLatestMessage();
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    _audioRecorder.dispose();
    _apiClient.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 780;

        void selectChat(int index) {
          setState(() {
            _selectedChatIndex = index;
          });
          _scrollToLatestMessage();
          if (isCompact) {
            Navigator.maybePop(context);
          }
        }

        final sidebar = ChatSidebar(
          chats: _chats,
          selectedIndex: _selectedChatIndex,
          onSelectChat: selectChat,
          onNewChat: () {
            _createNewChat();
            if (isCompact) {
              Navigator.maybePop(context);
            }
          },
          onRenameChat: (index) => _renameChat(index),
          onDeleteChat: (index) => _confirmDeleteChat(index),
        );

        final chatContent = Column(
          children: [
            ChatHeader(
              chat: _currentChat,
              onOpenSidebar: isCompact
                  ? () => _scaffoldKey.currentState?.openDrawer()
                  : null,
            ),
            Expanded(
              child: SafeArea(
                top: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 980),
                    child: Padding(
                      padding: EdgeInsets.all(isCompact ? 12 : 20),
                      child: Column(
                        children: [
                          Expanded(
                            child: ChatWindow(
                              messages: _currentChat?.messages ?? const [],
                              scrollController: _scrollController,
                            ),
                          ),
                          const SizedBox(height: 14),
                          ChatInputBar(
                            controller: _controller,
                            onSend: _sendMessage,
                            onFile: _pickAttachment,
                            onCamera: _capturePhoto,
                            onVoice: _toggleVoiceRecording,
                            isRecordingVoice: _isRecordingVoice,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );

        if (isCompact) {
          return Scaffold(
            key: _scaffoldKey,
            drawer: Drawer(width: 304, child: sidebar),
            body: Builder(builder: (context) => chatContent),
          );
        }

        return Scaffold(
          body: Row(
            children: [
              sidebar,
              Expanded(child: chatContent),
            ],
          ),
        );
      },
    );
  }
}

class RenameChatDialog extends StatefulWidget {
  final String initialTitle;

  const RenameChatDialog({super.key, required this.initialTitle});

  @override
  State<RenameChatDialog> createState() => _RenameChatDialogState();
}

class _RenameChatDialogState extends State<RenameChatDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Rename chat'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 42,
        decoration: const InputDecoration(
          labelText: 'Chat name',
          hintText: 'Enter chat name',
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}

/// Sidebar with chat history.
class ChatSidebar extends StatelessWidget {
  final List<ChatSession> chats;
  final int selectedIndex;
  final void Function(int index) onSelectChat;
  final VoidCallback onNewChat;
  final void Function(int index) onRenameChat;
  final void Function(int index) onDeleteChat;

  const ChatSidebar({
    super.key,
    required this.chats,
    required this.selectedIndex,
    required this.onSelectChat,
    required this.onNewChat,
    required this.onRenameChat,
    required this.onDeleteChat,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 292,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF102A43), Color(0xFF0B1324)],
        ),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    AgentAppLogo(size: 46),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'NIS Agent',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: onNewChat,
                    icon: const Icon(Icons.add_comment_outlined),
                    label: const Text('New chat'),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Chat history',
                    style: TextStyle(
                      color: Colors.white70,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Text(
                  '${chats.length}',
                  style: const TextStyle(color: Colors.white38),
                ),
              ],
            ),
          ),
          if (chats.isEmpty)
            const Expanded(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.all(22),
                  child: Text(
                    'No chats yet',
                    style: TextStyle(color: Colors.white54),
                  ),
                ),
              ),
            )
          else
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 16),
                itemCount: chats.length,
                itemBuilder: (context, index) {
                  final chat = chats[index];
                  final isSelected = index == selectedIndex;

                  return ChatHistoryTile(
                    chat: chat,
                    isSelected: isSelected,
                    onTap: () => onSelectChat(index),
                    onRename: () => onRenameChat(index),
                    onDelete: () => onDeleteChat(index),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class ChatHistoryTile extends StatelessWidget {
  final ChatSession chat;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  const ChatHistoryTile({
    super.key,
    required this.chat,
    required this.isSelected,
    required this.onTap,
    required this.onRename,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Material(
        color: isSelected
            ? Colors.white.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
            child: Row(
              children: [
                ChatGlyph(size: 38, selected: isSelected),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        chat.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: isSelected
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${chat.messages.length} messages',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Chat actions',
                  icon: const Icon(Icons.more_horiz, color: Colors.white60),
                  color: Colors.white,
                  onSelected: (value) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!context.mounted) return;

                      if (value == 'rename') {
                        onRename();
                      } else if (value == 'delete') {
                        onDelete();
                      }
                    });
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'rename',
                      child: Row(
                        children: [
                          Icon(Icons.drive_file_rename_outline),
                          SizedBox(width: 10),
                          Text('Rename'),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          Icon(Icons.delete_outline),
                          SizedBox(width: 10),
                          Text('Delete'),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ChatGlyph extends StatelessWidget {
  final double size;
  final bool selected;

  const ChatGlyph({super.key, required this.size, required this.selected});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: selected
            ? const Color(0xFFE0F2FE)
            : Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: selected
              ? const Color(0xFF67E8F9)
              : Colors.white.withValues(alpha: 0.08),
        ),
        boxShadow: selected
            ? [
                BoxShadow(
                  color: const Color(0xFF38BDF8).withValues(alpha: 0.22),
                  blurRadius: 12,
                  offset: const Offset(0, 5),
                ),
              ]
            : null,
      ),
      child: Icon(
        Icons.forum_outlined,
        color: selected ? const Color(0xFF0369A1) : Colors.white70,
        size: size * 0.5,
      ),
    );
  }
}

class AgentAppLogo extends StatelessWidget {
  final double size;

  const AgentAppLogo({super.key, required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(13),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0EA5A4), Color(0xFF2563EB)],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0EA5A4).withValues(alpha: 0.24),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            Icons.health_and_safety_outlined,
            color: Colors.white,
            size: size * 0.58,
          ),
          Positioned(
            right: size * 0.14,
            bottom: size * 0.14,
            child: Container(
              width: size * 0.28,
              height: size * 0.28,
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: Colors.white, width: 1.4),
              ),
              child: Icon(
                Icons.bolt,
                color: const Color(0xFF67E8F9),
                size: size * 0.18,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ConversationAvatar extends StatelessWidget {
  final String title;
  final bool active;
  final double size;

  const ConversationAvatar({
    super.key,
    required this.title,
    required this.active,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: active ? const Color(0xFFE0F2FE) : const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: active ? const Color(0xFF7DD3FC) : const Color(0xFFE2E8F0),
        ),
      ),
      alignment: Alignment.center,
      child: active
          ? Text(
              _initials(title),
              style: const TextStyle(
                color: Color(0xFF0369A1),
                fontSize: 13,
                fontWeight: FontWeight.w900,
              ),
            )
          : const Icon(
              Icons.forum_outlined,
              color: Color(0xFF64748B),
              size: 21,
            ),
    );
  }

  static String _initials(String title) {
    final words = title
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty)
        .take(2)
        .toList();

    if (words.isEmpty || title == 'New chat') {
      return 'AI';
    }

    return words.map((word) => word.substring(0, 1).toUpperCase()).join();
  }
}

class AssistantAvatar extends StatelessWidget {
  final double size;

  const AssistantAvatar({super.key, required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF0F766E),
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF0F766E).withValues(alpha: 0.18),
            blurRadius: 14,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: Icon(
        Icons.smart_toy_outlined,
        color: Colors.white,
        size: size * 0.52,
      ),
    );
  }
}

class HeaderStatusBadge extends StatelessWidget {
  const HeaderStatusBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 146,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'API ready',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF334155),
              fontSize: 14,
              fontWeight: FontWeight.w800,
              height: 1.05,
            ),
          ),
          SizedBox(height: 5),
          Text(
            'Founded by Nuts',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Color(0xFF64748B),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Top header of the chat area.
class ChatHeader extends StatelessWidget {
  final ChatSession? chat;
  final VoidCallback? onOpenSidebar;

  const ChatHeader({super.key, required this.chat, this.onOpenSidebar});

  @override
  Widget build(BuildContext context) {
    final title = chat?.title ?? 'Chat with NIS AI Agent';
    final subtitle = chat == null
        ? 'Ready for a new conversation'
        : '${chat!.messages.length} messages in this chat';

    return Container(
      height: 82,
      padding: const EdgeInsets.symmetric(horizontal: 28),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showStatus = constraints.maxWidth > 520;

          return Row(
            children: [
              if (onOpenSidebar != null) ...[
                IconButton(
                  tooltip: 'Open chats',
                  onPressed: onOpenSidebar,
                  icon: const Icon(Icons.menu),
                ),
                const SizedBox(width: 6),
              ],
              ConversationAvatar(title: title, active: chat != null, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title == 'New chat' ? 'Chat with NIS AI Agent' : title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              if (showStatus) ...const [
                SizedBox(width: 12),
                HeaderStatusBadge(),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// Main chat message container.
class ChatWindow extends StatelessWidget {
  final List<ChatMessage> messages;
  final ScrollController scrollController;

  const ChatWindow({
    super.key,
    required this.messages,
    required this.scrollController,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: messages.isEmpty
          ? const EmptyChatState()
          : ListView.builder(
              controller: scrollController,
              padding: const EdgeInsets.all(20),
              itemCount: messages.length,
              itemBuilder: (context, index) {
                return MessageBubble(message: messages[index]);
              },
            ),
    );
  }
}

class EmptyChatState extends StatelessWidget {
  const EmptyChatState({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const AssistantAvatar(size: 58),
            const SizedBox(height: 18),
            const Text(
              'NIS AI Agent',
              style: TextStyle(
                color: Color(0xFF0F172A),
                fontSize: 24,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: const Text(
                'Send a text, file, photo or voice message to begin.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Color(0xFF64748B),
                  fontSize: 15,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom input bar with text, file, photo and voice actions.
class ChatInputBar extends StatelessWidget {
  final TextEditingController controller;
  final VoidCallback onSend;
  final VoidCallback onFile;
  final VoidCallback onCamera;
  final VoidCallback onVoice;
  final bool isRecordingVoice;

  const ChatInputBar({
    super.key,
    required this.controller,
    required this.onSend,
    required this.onFile,
    required this.onCamera,
    required this.onVoice,
    required this.isRecordingVoice,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 560;
          final actions = [
            IconButton.outlined(
              onPressed: onFile,
              tooltip: 'Attach file or photo',
              icon: const Icon(Icons.attach_file),
            ),
            const SizedBox(width: 8),
            IconButton.outlined(
              onPressed: onCamera,
              tooltip: 'Take photo',
              icon: const Icon(Icons.photo_camera_outlined),
            ),
            const SizedBox(width: 8),
            IconButton(
              onPressed: onVoice,
              tooltip: isRecordingVoice ? 'Send voice message' : 'Record voice',
              style: IconButton.styleFrom(
                backgroundColor: isRecordingVoice
                    ? const Color(0xFFDC2626)
                    : Colors.transparent,
                foregroundColor: isRecordingVoice ? Colors.white : null,
                side: BorderSide(
                  color: isRecordingVoice
                      ? const Color(0xFFDC2626)
                      : Theme.of(context).colorScheme.outline,
                ),
              ),
              icon: Icon(isRecordingVoice ? Icons.stop : Icons.mic_none),
            ),
          ];

          final textField = TextField(
            controller: controller,
            minLines: 1,
            maxLines: isCompact ? 4 : 1,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => onSend(),
            decoration: InputDecoration(
              hintText: 'Write message...',
              filled: true,
              fillColor: const Color(0xFFF8FAFC),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          );

          final sendButton = IconButton.filled(
            onPressed: onSend,
            tooltip: 'Send',
            icon: const Icon(Icons.send),
          );

          if (isCompact) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(children: actions),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: textField),
                    const SizedBox(width: 10),
                    sendButton,
                  ],
                ),
              ],
            );
          }

          return Row(
            children: [
              ...actions,
              const SizedBox(width: 10),
              Expanded(child: textField),
              const SizedBox(width: 10),
              sendButton,
            ],
          );
        },
      ),
    );
  }
}

/// Message bubble widget.
class MessageBubble extends StatelessWidget {
  final ChatMessage message;

  const MessageBubble({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    if (message.isUser) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          constraints: const BoxConstraints(maxWidth: 520),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF0EA5A4), Color(0xFF2563EB)],
            ),
            borderRadius: BorderRadius.circular(18),
          ),
          child: MessageContent(message: message, isUser: true),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AssistantAvatar(size: 36),
        const SizedBox(width: 10),
        Flexible(
          child: Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            constraints: const BoxConstraints(maxWidth: 520),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(20),
            ),
            child: MessageContent(message: message, isUser: false),
          ),
        ),
      ],
    );
  }
}

class MessageContent extends StatelessWidget {
  final ChatMessage message;
  final bool isUser;

  const MessageContent({
    super.key,
    required this.message,
    required this.isUser,
  });

  @override
  Widget build(BuildContext context) {
    final attachment = message.attachment;

    if (attachment == null) {
      return Text(
        message.text,
        style: TextStyle(
          color: isUser ? Colors.white : const Color(0xFF0F172A),
          fontSize: 16,
        ),
      );
    }

    return switch (attachment.type) {
      AttachmentType.photo => PhotoAttachmentPreview(attachment: attachment),
      AttachmentType.file || AttachmentType.voice => FileAttachmentPreview(
        attachment: attachment,
        isUser: isUser,
      ),
    };
  }
}

class PhotoAttachmentPreview extends StatelessWidget {
  final FileAttachment attachment;

  const PhotoAttachmentPreview({super.key, required this.attachment});

  @override
  Widget build(BuildContext context) {
    final bytes = attachment.bytes;

    if (bytes == null) {
      return FileAttachmentPreview(attachment: attachment, isUser: true);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Image.memory(
        bytes,
        width: 280,
        height: 200,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) {
          return FileAttachmentPreview(attachment: attachment, isUser: true);
        },
      ),
    );
  }
}

class FileAttachmentPreview extends StatelessWidget {
  final FileAttachment attachment;
  final bool isUser;

  const FileAttachmentPreview({
    super.key,
    required this.attachment,
    required this.isUser,
  });

  @override
  Widget build(BuildContext context) {
    final foregroundColor = isUser ? Colors.white : const Color(0xFF0F172A);
    final mutedColor = isUser ? Colors.white70 : const Color(0xFF64748B);
    final icon = switch (attachment.type) {
      AttachmentType.photo => Icons.image_outlined,
      AttachmentType.voice => Icons.graphic_eq,
      AttachmentType.file => Icons.description_outlined,
    };

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 240, maxWidth: 360),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: isUser ? Colors.white24 : const Color(0xFFE2E8F0),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: foregroundColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  attachment.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foregroundColor,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  attachment.readableSize,
                  style: TextStyle(color: mutedColor, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One chat session in history.
class ChatSession {
  String? id;
  String title;
  List<ChatMessage> messages;

  ChatSession({this.id, required this.title, required this.messages});

  factory ChatSession.fromJson(Map<String, dynamic> json) {
    final messages = (json['messages'] as List<dynamic>? ?? [])
        .map((item) => ChatMessage.fromJson(item as Map<String, dynamic>))
        .toList();

    return ChatSession(
      id: json['id'] as String?,
      title: json['title'] as String? ?? 'New chat',
      messages: messages,
    );
  }
}

/// One message in the chat.
class ChatMessage {
  final String text;
  final bool isUser;
  final FileAttachment? attachment;

  ChatMessage({required this.text, required this.isUser, this.attachment});

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final attachmentJson = json['attachment'] as Map<String, dynamic>?;

    return ChatMessage(
      text: json['text'] as String? ?? '',
      isUser: json['role'] == 'user',
      attachment: attachmentJson == null
          ? null
          : FileAttachment(
              name: attachmentJson['name'] as String? ?? 'Attachment',
              bytes: null,
              size: (attachmentJson['size'] as num?)?.toInt() ?? 0,
              contentType: attachmentJson['contentType'] as String?,
              type: attachmentTypeFromApiValue(
                attachmentJson['type'] as String? ?? 'file',
              ),
            ),
    );
  }
}

enum AttachmentType { photo, file, voice }

class FileAttachment {
  final String name;
  final Uint8List? bytes;
  final int size;
  final AttachmentType type;
  final String? contentType;

  const FileAttachment({
    required this.name,
    required this.bytes,
    required this.size,
    required this.type,
    this.contentType,
  });

  String get readableSize {
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
    return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class ChatApiClient {
  static final Uri _baseUri = Uri.parse(
    const String.fromEnvironment(
      'API_BASE_URL',
      defaultValue: 'http://localhost:5184',
    ),
  );

  final http.Client _client;

  ChatApiClient({http.Client? client}) : _client = client ?? http.Client();

  Future<List<ChatSession>> fetchChats() async {
    final response = await _client.get(_apiUri('/api/chats'));
    _throwIfNotSuccessful(response);

    final decoded = jsonDecode(response.body) as List<dynamic>;
    return decoded
        .map((item) => ChatSession.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<ChatSession> createChat({required String title}) async {
    final response = await _client.post(
      _apiUri('/api/chats'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'title': title}),
    );
    _throwIfNotSuccessful(response);

    return ChatSession.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  Future<void> deleteChat(String chatId) async {
    final response = await _client.delete(_apiUri('/api/chats/$chatId'));
    _throwIfNotSuccessful(response, allowNoContent: true);
  }

  Future<ChatSession> renameChat({
    required String chatId,
    required String title,
  }) async {
    final response = await _client.patch(
      _apiUri('/api/chats/$chatId/title'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'title': title}),
    );
    _throwIfNotSuccessful(response);

    return ChatSession.fromJson(
      jsonDecode(response.body) as Map<String, dynamic>,
    );
  }

  Future<SendMessageApiResponse> sendMessage({
    required String chatId,
    required String text,
    FileAttachment? attachment,
  }) async {
    if (attachment == null) {
      return _sendTextMessage(chatId: chatId, text: text);
    }

    final request = http.MultipartRequest(
      'POST',
      _apiUri('/api/chats/$chatId/messages'),
    );

    request.fields['text'] = text;
    request.fields['attachmentType'] = attachment.type.apiValue;
    request.files.add(
      http.MultipartFile.fromBytes(
        'attachment',
        attachment.bytes ?? Uint8List(0),
        filename: attachment.name,
        contentType: attachment.mediaType,
      ),
    );

    final streamedResponse = await _client.send(request);
    final response = await http.Response.fromStream(streamedResponse);
    _throwIfNotSuccessful(response);

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    return SendMessageApiResponse.fromJson(decoded);
  }

  Future<SendMessageApiResponse> _sendTextMessage({
    required String chatId,
    required String text,
  }) async {
    final response = await _client.post(
      _apiUri('/api/chats/$chatId/messages/text'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'text': text}),
    );
    _throwIfNotSuccessful(response);

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    return SendMessageApiResponse.fromJson(decoded);
  }

  Uri _apiUri(String path) => _baseUri.replace(path: path);

  void _throwIfNotSuccessful(
    http.Response response, {
    bool allowNoContent = false,
  }) {
    if (allowNoContent && response.statusCode == 204) return;

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, response.body);
    }
  }

  void dispose() {
    _client.close();
  }
}

extension FileAttachmentMediaType on FileAttachment {
  MediaType? get mediaType {
    final value = contentType;
    if (value == null || value.trim().isEmpty) return null;

    try {
      return MediaType.parse(value);
    } on FormatException {
      return null;
    }
  }
}

class SendMessageApiResponse {
  final ChatSession chat;
  final ChatMessage assistantMessage;

  const SendMessageApiResponse({
    required this.chat,
    required this.assistantMessage,
  });

  factory SendMessageApiResponse.fromJson(Map<String, dynamic> json) {
    return SendMessageApiResponse(
      chat: ChatSession.fromJson(json['chat'] as Map<String, dynamic>),
      assistantMessage: ChatMessage.fromJson(
        json['assistantMessage'] as Map<String, dynamic>,
      ),
    );
  }
}

class ApiException implements Exception {
  final int statusCode;
  final String body;

  const ApiException(this.statusCode, this.body);

  @override
  String toString() => 'API request failed ($statusCode): $body';
}

extension AttachmentTypeApiValue on AttachmentType {
  String get apiValue {
    return switch (this) {
      AttachmentType.photo => 'photo',
      AttachmentType.file => 'file',
      AttachmentType.voice => 'voice',
    };
  }
}

AttachmentType attachmentTypeFromApiValue(String value) {
  return switch (value) {
    'photo' => AttachmentType.photo,
    'voice' => AttachmentType.voice,
    _ => AttachmentType.file,
  };
}
