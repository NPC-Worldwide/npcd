/// Generic NPC chat page widget.
///
/// This widget is intentionally decoupled from any concrete NPC service
/// implementation. The host app provides a service that implements
/// [NpcChatService]; the page only needs message history, send streams, and
/// conversation management.
library;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Events emitted by an agent-mode chat stream.
sealed class NpcChatEvent {}

/// The agent is thinking / planning.
class NpcChatThinking extends NpcChatEvent {
  /// Human-readable thinking message.
  final String message;

  NpcChatThinking(this.message);
}

/// The agent is invoking a tool/jinx.
class NpcChatToolCall extends NpcChatEvent {
  /// Name of the tool being called.
  final String toolName;

  NpcChatToolCall(this.toolName);
}

/// The agent received a tool/jinx result.
class NpcChatToolResult extends NpcChatEvent {
  /// Name of the tool.
  final String toolName;

  /// String result returned by the tool.
  final String result;

  NpcChatToolResult(this.toolName, this.result);
}

/// A final text response from the agent.
class NpcChatResponse extends NpcChatEvent {
  /// Response text.
  final String text;

  NpcChatResponse(this.text);
}

/// An error occurred while generating the response.
class NpcChatError extends NpcChatEvent {
  /// Error description.
  final String error;

  NpcChatError(this.error);
}

/// Minimal service contract for [NpcChatPage].
///
/// Host apps can adapt their existing chat services to this interface
/// without changing the page itself.
abstract interface class NpcChatService {
  /// Whether the underlying model/service is ready.
  bool get isInitialized;

  /// Initialize the service with a model or configuration path.
  Future<bool> initialize(String path);

  /// Current conversation message history.
  ///
  /// Each message map should contain at least `role` and `content`.
  List<Map<String, dynamic>> get history;

  /// The active conversation id, if any.
  String? get currentConversationId;

  /// The last error message, if any.
  String? get lastError;

  /// Send a normal message and receive the response as text chunks.
  Stream<String> sendMessageStream(String message);

  /// Send a message in agent mode and receive structured events.
  Stream<NpcChatEvent> sendAgentMessageStream(String message);

  /// Return a list of recent conversations.
  ///
  /// Each entry should contain `conversation_id`, `last_message`, and
  /// `message_count`.
  Future<List<Map<String, dynamic>>> getPastConversations();

  /// Return a short preview string for [conversationId].
  Future<String> getConversationPreview(String conversationId);

  /// Delete a conversation and all its messages.
  Future<void> deleteConversation(String conversationId);

  /// Load an existing conversation into [history].
  Future<void> loadConversation(String conversationId);

  /// Start a new conversation.
  Future<void> startNewConversation();

  /// Clear the current conversation history.
  Future<void> clearHistory();
}

/// Generic NPC chat page.
class NpcChatPage extends StatefulWidget {
  /// Chat service backing the page.
  final NpcChatService chatService;

  /// AppBar title.
  final String title;

  /// Optional seed color for the page theme.
  final Color? seedColor;

  /// Optional background color.
  final Color? backgroundColor;

  /// Create a generic NPC chat page.
  const NpcChatPage({
    required this.chatService,
    required this.title,
    this.seedColor,
    this.backgroundColor,
    super.key,
  });

  @override
  State<NpcChatPage> createState() => _NpcChatPageState();
}

class _NpcChatPageState extends State<NpcChatPage> {
  final TextEditingController _chatController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  bool _isSending = false;
  bool _agentMode = false;
  String _currentResponse = '';

  Color get _effectiveBackground =>
      widget.backgroundColor ?? (Theme.of(context).brightness == Brightness.dark ? Colors.black : Colors.white);

  bool get _isDark => ThemeData.estimateBrightnessForColor(_effectiveBackground) == Brightness.dark;

  @override
  void dispose() {
    _chatController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _sendMessage() async {
    final text = _chatController.text.trim();
    if (text.isEmpty) return;
    if (!widget.chatService.isInitialized) {
      _showNotInitializedSnackBar();
      return;
    }

    _chatController.clear();

    setState(() {
      _isSending = true;
      _currentResponse = '';
    });
    _scrollToBottom();

    try {
      if (_agentMode) {
        await for (final event in widget.chatService.sendAgentMessageStream(text)) {
          setState(() {
            _currentResponse = switch (event) {
              NpcChatThinking e => e.message,
              NpcChatToolCall e => 'Using ${e.toolName}...',
              NpcChatToolResult e => '${e.toolName}: ${e.result}',
              NpcChatResponse e => e.text,
              NpcChatError e => 'Error: ${e.error}',
            };
          });
          _scrollToBottom();
        }
      } else {
        await for (final chunk in widget.chatService.sendMessageStream(text)) {
          setState(() {
            _currentResponse += chunk;
          });
          _scrollToBottom();
        }
      }

      setState(() {
        _isSending = false;
        _currentResponse = '';
      });
    } catch (e) {
      setState(() {
        _isSending = false;
        _currentResponse = '';
      });
      _showErrorSnackBar(e.toString());
    }
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showNotInitializedSnackBar() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Chat service is not initialized.'),
        backgroundColor: Colors.orange,
      ),
    );
  }

  void _showErrorSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red,
      ),
    );
  }

  Future<void> _showConversationHistory() async {
    final conversations = await widget.chatService.getPastConversations();

    if (!mounted) return;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.6,
        minChildSize: 0.3,
        maxChildSize: 0.9,
        expand: false,
        builder: (context, scrollController) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Past Conversations',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: conversations.isEmpty
                  ? const Center(child: Text('No past conversations'))
                  : ListView.builder(
                      controller: scrollController,
                      itemCount: conversations.length,
                      itemBuilder: (context, index) {
                        final conv = conversations[index];
                        final convId = conv['conversation_id'] as String?;
                        final lastMessage = conv['last_message'] as String?;
                        final messageCount = conv['message_count'] as int? ?? 0;
                        final isCurrent = convId == widget.chatService.currentConversationId;

                        String formattedDate = 'Unknown';
                        if (lastMessage != null) {
                          try {
                            final date = DateTime.parse(lastMessage);
                            formattedDate = DateFormat('MMM d, y h:mm a').format(date);
                          } catch (_) {
                            formattedDate = lastMessage;
                          }
                        }

                        return FutureBuilder<String>(
                          future: convId != null
                              ? widget.chatService.getConversationPreview(convId)
                              : Future.value('No preview'),
                          builder: (context, snapshot) {
                            final preview = snapshot.data ?? 'Loading...';
                            return ListTile(
                              leading: Icon(
                                isCurrent ? Icons.chat : Icons.chat_bubble_outline,
                                color: isCurrent ? Colors.blue : null,
                              ),
                              title: Text(
                                preview,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
                                ),
                              ),
                              subtitle: Text('$formattedDate • $messageCount messages'),
                              trailing: convId != null
                                  ? IconButton(
                                      icon: const Icon(Icons.delete, color: Colors.red, size: 20),
                                      onPressed: () async {
                                        await widget.chatService.deleteConversation(convId);
                                        if (!context.mounted) return;
                                        Navigator.pop(context);
                                        _showConversationHistory();
                                      },
                                    )
                                  : null,
                              onTap: () async {
                                if (convId == null) return;
                                await widget.chatService.loadConversation(convId);
                                if (!context.mounted) return;
                                Navigator.pop(context);
                                setState(() {});
                              },
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final messages = widget.chatService.history;

    return Theme(
      data: widget.seedColor != null
          ? ThemeData.from(colorScheme: ColorScheme.fromSeed(seedColor: widget.seedColor!), useMaterial3: true)
          : Theme.of(context),
      child: Scaffold(
        backgroundColor: _effectiveBackground,
        appBar: AppBar(
          title: Text(widget.title),
          elevation: 0,
          actions: [
            IconButton(
              icon: Icon(
                Icons.auto_fix_high,
                color: _agentMode ? Colors.tealAccent : null,
              ),
              tooltip: _agentMode ? 'Agent mode on' : 'Agent mode off',
              onPressed: () {
                setState(() {
                  _agentMode = !_agentMode;
                });
              },
            ),
            IconButton(
              icon: const Icon(Icons.history),
              tooltip: 'Past conversations',
              onPressed: _showConversationHistory,
            ),
            IconButton(
              icon: const Icon(Icons.add),
              tooltip: 'New chat',
              onPressed: () async {
                await widget.chatService.startNewConversation();
                setState(() {});
              },
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Clear chat',
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Clear Chat'),
                    content: const Text('Delete all messages in the current conversation?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Clear', style: TextStyle(color: Colors.red)),
                      ),
                    ],
                  ),
                );
                if (confirmed == true) {
                  await widget.chatService.clearHistory();
                  setState(() {});
                }
              },
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: messages.isEmpty && !_isSending
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.chat_bubble_outline,
                            size: 64,
                            color: _isDark ? Colors.white24 : Colors.black26,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Start a conversation',
                            style: TextStyle(
                              color: _isDark ? Colors.white54 : Colors.black54,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      controller: _scrollController,
                      padding: const EdgeInsets.all(16),
                      itemCount: messages.length + (_isSending ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == messages.length && _isSending) {
                          return _buildMessageBubble(
                            _currentResponse.isEmpty ? '...' : _currentResponse,
                            false,
                            isStreaming: true,
                          );
                        }

                        final message = messages[index];
                        final isUser = message['role'] == 'user';
                        final content = message['content'] as String? ?? '';
                        return _buildMessageBubble(content, isUser);
                      },
                    ),
            ),
            Container(
              decoration: BoxDecoration(
                color: _isDark ? Colors.grey[900] : Colors.grey[200],
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.1),
                    blurRadius: 4,
                    offset: const Offset(0, -2),
                  ),
                ],
              ),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _chatController,
                      style: TextStyle(
                        color: _isDark ? Colors.white : Colors.black,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Ask me anything...',
                        hintStyle: TextStyle(
                          color: _isDark ? Colors.white54 : Colors.black54,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        filled: true,
                        fillColor: _isDark ? Colors.grey[800] : Colors.white,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                      ),
                      maxLines: null,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    decoration: const BoxDecoration(
                      color: Colors.blue,
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      icon: _isSending
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send, color: Colors.white),
                      onPressed: _isSending ? null : _sendMessage,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMessageBubble(
    String text,
    bool isUser, {
    bool isStreaming = false,
  }) {
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.75,
        ),
        decoration: BoxDecoration(
          color: isUser
              ? Colors.blue
              : (_isDark ? Colors.grey[800] : Colors.grey[300]),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                text,
                style: TextStyle(
                  color: isUser
                      ? Colors.white
                      : (_isDark ? Colors.white : Colors.black87),
                  fontSize: 15,
                ),
              ),
            ),
            if (isStreaming) ...[
              const SizedBox(width: 8),
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: _isDark ? Colors.white54 : Colors.black54,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
