import 'dart:typed_data';

import 'package:file/memory.dart';
import 'package:kestrel/kestrel.dart';
import 'package:test/test.dart';

void main() {
  group('EnvironmentResolver', () {
    test('infers Flutter app directory when pubspec.yaml has flutter:', () {
      final fs = MemoryFileSystem();
      fs.directory('/work/my_app').createSync(recursive: true);
      fs.file('/work/my_app/pubspec.yaml').writeAsStringSync('''
name: my_app
dependencies:
  flutter:
    sdk: flutter
''');
      fs.directory('/work/pure_dart').createSync(recursive: true);
      fs.file('/work/pure_dart/pubspec.yaml').writeAsStringSync('''
name: pure_dart
dependencies:
  args: ^2.7.0
''');

      final resolver = EnvironmentResolver(fileSystem: fs);
      expect(resolver.inferAppDir(workingDir: '/work/my_app'), '/work/my_app');
      expect(resolver.inferAppDir(workingDir: '/work/pure_dart'), isNull);
      expect(
        resolver.inferAppDir(explicit: '/custom', workingDir: '/work/my_app'),
        '/custom',
      );
    });

    test('infers first non-embedding model from LLM endpoint', () async {
      const resolver = EnvironmentResolver();
      const client = _StubModelsClient(<String>[
        'text-embedding-nomic-embed-text-v1.5',
        'google/gemma-4-12b',
        'qwen/qwen3.6-35b-a3b',
      ]);

      final auto = await resolver.inferModel(llmClient: client);
      expect(auto.model, 'google/gemma-4-12b');
      expect(auto.inferred, isTrue);

      final explicit = await resolver.inferModel(
        llmClient: client,
        explicitModel: 'qwen/qwen3.6-35b-a3b',
      );
      expect(explicit.model, 'qwen/qwen3.6-35b-a3b');
      expect(explicit.inferred, isFalse);
    });
  });
}

final class _StubModelsClient implements LlmClient {
  const _StubModelsClient(this._models);
  final List<String> _models;

  @override
  Future<LlmResponse> complete({
    required String systemPrompt,
    required String userPrompt,
    Uint8List? imagePng,
  }) => throw UnimplementedError();

  @override
  Future<List<String>> listModels() async => _models;
}
