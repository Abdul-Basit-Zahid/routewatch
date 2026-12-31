// A small AI agent: the model picks a tool, we run it, and the model sees the result.
import 'dart:convert';
import 'package:http/http.dart' as http;

/// The "brain". It reads the conversation and returns the next step:
/// {"tool": "name", "args": {...}}
abstract class Llm {
  Future<Map<String, dynamic>> next(List<Map<String, String>> messages, List<String> tools);
}

/// A language model behind the chat format that most AI services share.
/// With an AI_KEY it is an online service: Google's Gemini, or the one that AI_URL names, such as
/// DeepSeek. Without one it is Ollama on the developer's
/// computer: "adb reverse tcp:11434 tcp:11434" lets a phone on the cable, or an emulator, reach it.
class ChatLlm implements Llm {
  static const key = String.fromEnvironment('AI_KEY');
  static const url = key == ''
      ? 'http://127.0.0.1:11434/v1'
      : String.fromEnvironment('AI_URL', defaultValue: 'https://generativelanguage.googleapis.com/v1beta/openai');
  static const model =
      key == '' ? 'qwen2.5-coder:1.5b' : String.fromEnvironment('AI_MODEL', defaultValue: 'gemini-3.5-flash-lite');
  static const deepSeek = url == 'https://api.deepseek.com';

  /// Loads the local model early, so the first question is not slow.
  static Future<void> warmUp() async {
    if (key != '') return;
    try {
      await const ChatLlm().next([{'role': 'user', 'content': 'hello'}], ['finish']);
    } catch (_) {
      // No model running: the app uses its rules instead.
    }
  }

  const ChatLlm();

  @override
  Future<Map<String, dynamic>> next(List<Map<String, String>> messages, List<String> tools) async {
    final body = {
      'model': model,
      // DeepSeek takes no schema, so the tools are named in words and it is asked for json.
      'messages': [
        if (deepSeek) {'role': 'system', 'content': 'Answer in json: {"tool": one of ${tools.join(', ')}, "args": {}}'},
        ...messages,
      ],
      if (deepSeek) 'thinking': {'type': 'disabled'}, // it answers much sooner without
      'temperature': 0,
      'max_tokens': key == '' ? 80 : 1000, // a step is short, but an online model may think first
      // Forces the reply to be one valid step.
      'response_format': deepSeek ? {'type': 'json_object'} : {
        'type': 'json_schema',
        'json_schema': {
          'name': 'step',
          'schema': {
            'type': 'object',
            'properties': {
              'tool': {'type': 'string', 'enum': tools},
              'args': {'type': 'object'},
            },
            'required': ['tool', 'args'],
          },
        },
      },
    };
    Future<http.Response> send() => http
        .post(
          Uri.parse('$url/chat/completions'),
          headers: {'Content-Type': 'application/json', if (key != '') 'Authorization': 'Bearer $key'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: key == '' ? 45 : 12));
    http.Response response;
    try {
      response = await send();
    } on http.ClientException {
      // The connection dropped. Give it a moment to come back, then try once more.
      await Future.delayed(const Duration(seconds: 3));
      response = await send();
    }
    if (response.statusCode != 200) throw Exception('AI error ${response.statusCode}'); // 429: today's free use is up
    return jsonDecode(jsonDecode(utf8.decode(response.bodyBytes))['choices'][0]['message']['content']);
  }
}

/// Command pattern: one thing the agent is allowed to do.
class AgentTool {
  final String name, help;
  final Object Function(Map<String, dynamic> args) run;
  const AgentTool(this.name, this.help, this.run);
}

class Agent {
  final Llm llm;
  final String instructions;
  final List<AgentTool> tools;
  const Agent(this.llm, this.instructions, this.tools);

  /// Runs tools until the model calls "finish".
  /// Every step is written to [log] so the user can see what happened.
  Future<Map<String, dynamic>> run(String request, List<String> log) async {
    final messages = [
      {
        'role': 'system',
        'content': '$instructions\nReply with ONE step: {"tool": name, "args": {...}}.\nTools:\n'
            '${tools.map((t) => t.help).join('\n')}',
      },
      {'role': 'user', 'content': request},
    ];
    for (var step = 0; step < 4; step++) {
      // The first step must use a tool, so the model cannot answer without looking.
      final names = [...tools.map((t) => t.name), if (step > 0) 'finish'];
      final reply = await llm.next(messages, names);
      final args = Map<String, dynamic>.from(reply['args'] ?? {});
      log.add('${reply['tool']}(${args.values.join(', ')})');
      if (reply['tool'] == 'finish') return args;
      final tool = tools.firstWhere((t) => t.name == reply['tool']);
      final result = tool.run(args);
      messages.add({'role': 'assistant', 'content': jsonEncode(reply)});
      messages.add({'role': 'user', 'content': 'Result: ${jsonEncode(result)}\nNow call finish.'});
    }
    throw Exception('The agent did not finish');
  }
}
