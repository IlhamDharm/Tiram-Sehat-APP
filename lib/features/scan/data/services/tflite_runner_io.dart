import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'tflite_runner.dart';

Future<TfliteRunner> createPlatformTfliteRunner({
  required Uint8List modelBytes,
  int threads = 4,
}) {
  return _IsolateTfliteRunner.create(
    modelBytes: modelBytes,
    threads: threads,
  );
}

class _InitRequest {
  final SendPort replyPort;
  final TransferableTypedData modelData;
  final int threads;

  const _InitRequest({
    required this.replyPort,
    required this.modelData,
    required this.threads,
  });
}

class _InferenceRequest {
  final int id;
  final TransferableTypedData imageData;

  const _InferenceRequest({
    required this.id,
    required this.imageData,
  });
}

class _CloseRequest {
  const _CloseRequest();
}

/// Menjalankan interpreter TFLite v8 pada background [Isolate] persisten agar
/// pemrosesan gambar 416x416 dan inferensi tidak memblokir UI thread.
class _IsolateTfliteRunner implements TfliteRunner {
  _IsolateTfliteRunner._(
    this._isolate,
    this._commandPort,
    this._responsePort,
  ) {
    _responseSub = _responsePort.listen(_handleWorkerMessage);
  }

  final Isolate _isolate;
  final SendPort _commandPort;
  final ReceivePort _responsePort;
  late final StreamSubscription<dynamic> _responseSub;
  final Map<int, Completer<List<double>>> _pending = {};
  int _nextRequestId = 0;
  bool _closed = false;

  static Future<_IsolateTfliteRunner> create({
    required Uint8List modelBytes,
    int threads = 4,
  }) async {
    final initReceive = ReceivePort();
    final responsePort = ReceivePort();

    final isolate = await Isolate.spawn(
      _workerEntry,
      _InitRequest(
        replyPort: initReceive.sendPort,
        modelData: TransferableTypedData.fromList([modelBytes]),
        threads: threads,
      ),
      debugName: 'TiramSehatTfliteWorker',
    );

    final initResult = await initReceive.first;
    initReceive.close();

    if (initResult is Map && initResult['error'] != null) {
      responsePort.close();
      isolate.kill(priority: Isolate.immediate);
      final errorType = initResult['type'] as String? ?? '';
      final errorMessage = initResult['error'] as String;
      if (errorType == 'unsupported') {
        throw UnsupportedError(errorMessage);
      }
      throw StateError(errorMessage);
    }

    final commandPort = initResult as SendPort;
    commandPort.send(responsePort.sendPort);

    return _IsolateTfliteRunner._(
      isolate,
      commandPort,
      responsePort,
    );
  }

  @override
  Future<List<double>> run(Uint8List imageBytes) {
    if (_closed) {
      return Future.error(StateError('TFLite runner sudah ditutup.'));
    }
    final id = ++_nextRequestId;
    final completer = Completer<List<double>>();
    _pending[id] = completer;

    _commandPort.send(
      _InferenceRequest(
        id: id,
        imageData: TransferableTypedData.fromList([imageBytes]),
      ),
    );
    return completer.future;
  }

  void _handleWorkerMessage(dynamic message) {
    if (message is! Map) return;
    final id = message['id'] as int?;
    if (id == null) return;
    final completer = _pending.remove(id);
    if (completer == null || completer.isCompleted) return;

    final error = message['error'] as String?;
    if (error != null) {
      final errorType = message['type'] as String? ?? '';
      if (errorType == 'format') {
        completer.completeError(FormatException(error));
      } else {
        completer.completeError(StateError(error));
      }
      return;
    }

    final rawList = (message['probs'] as List).cast<double>();
    completer.complete(rawList);
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;

    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('TFLite runner ditutup.'));
      }
    }
    _pending.clear();

    try {
      _commandPort.send(const _CloseRequest());
    } catch (_) {}

    await _responseSub.cancel();
    _responsePort.close();
    _isolate.kill(priority: Isolate.immediate);
  }

  static Future<void> _workerEntry(_InitRequest init) async {
    Interpreter? interpreter;
    try {
      final modelBytes = init.modelData.materialize().asUint8List();
      final options = InterpreterOptions()..threads = init.threads;
      interpreter = Interpreter.fromBuffer(modelBytes, options: options);
    } on ArgumentError catch (e) {
      // Terjadi bila library native libtensorflowlite_c tidak tersedia di platform host.
      init.replyPort.send({
        'type': 'unsupported',
        'error': 'Runtime native TFLite tidak tersedia di perangkat ini: $e',
      });
      return;
    } on UnsupportedError catch (e) {
      init.replyPort.send({
        'type': 'unsupported',
        'error': e.message ?? e.toString(),
      });
      return;
    } catch (e) {
      init.replyPort.send({
        'type': 'error',
        'error': 'Gagal memuat model TFLite on-device: $e',
      });
      return;
    }

    final commandPort = ReceivePort();
    init.replyPort.send(commandPort.sendPort);

    SendPort? responsePort;

    await for (final message in commandPort) {
      if (message is SendPort) {
        responsePort = message;
        continue;
      }

      if (message is _CloseRequest) {
        break;
      }

      if (message is _InferenceRequest) {
        try {
          // Ambil tensor input segar di tiap inferensi karena model end2end v8
          // memiliki op ROI dinamis (SLICE/RESIZE_BILINEAR) yang dapat merelokasi
          // pointer tensor internal saat invoke().
          final inputTensor = interpreter.getInputTensor(0);
          final inputShape = inputTensor.shape;
          final inputHeight =
              inputShape.length >= 3 && inputShape[1] > 0 ? inputShape[1] : 416;
          final inputWidth =
              inputShape.length >= 3 && inputShape[2] > 0 ? inputShape[2] : 416;
          final inputType = inputTensor.type;

          final imageBytes = message.imageData.materialize().asUint8List();
          final rgbBytes = preprocessImageToRgbBytes(
            imageBytes,
            width: inputWidth,
            height: inputHeight,
          );

          final Uint8List inputPayload;
          if (inputType == TensorType.uint8) {
            inputPayload = rgbBytes;
          } else {
            final floatInput = rgbBytesToFloat32Input(rgbBytes);
            inputPayload = floatInput.buffer.asUint8List(
              floatInput.offsetInBytes,
              floatInput.lengthInBytes,
            );
          }

          if (inputTensor.numBytes() != inputPayload.length) {
            interpreter.resizeInputTensor(0, [1, inputHeight, inputWidth, 3]);
            interpreter.allocateTensors();
          }

          interpreter.getInputTensor(0).setTo(inputPayload);
          interpreter.invoke();

          // Ambil tensor output segar SETELAH invoke() selesai.
          final outputTensor = interpreter.getOutputTensor(0);
          final outputType = outputTensor.type;
          final outputByteSize = outputTensor.numBytes();
          if (outputByteSize <= 0) {
            throw StateError(
              'Output tensor kosong setelah invoke '
              '(shape=${outputTensor.shape}, type=$outputType, bytes=$outputByteSize).',
            );
          }

          final rawOutputBytes = Uint8List.fromList(outputTensor.data);
          final List<double> rawValues;
          if (outputType == TensorType.uint8) {
            final params = outputTensor.params;
            rawValues = [
              for (final b in rawOutputBytes)
                (b - params.zeroPoint) * params.scale,
            ];
          } else if (outputType == TensorType.int8) {
            final params = outputTensor.params;
            final signed = Int8List.view(
              rawOutputBytes.buffer,
              rawOutputBytes.offsetInBytes,
              rawOutputBytes.lengthInBytes,
            );
            rawValues = [
              for (final b in signed) (b - params.zeroPoint) * params.scale,
            ];
          } else {
            final floats = rawOutputBytes.buffer.asFloat32List(
              rawOutputBytes.offsetInBytes,
              rawOutputBytes.lengthInBytes ~/ 4,
            );
            rawValues = [for (final f in floats) f.toDouble()];
          }

          final probs = normalizeProbabilities(rawValues);
          responsePort?.send({
            'id': message.id,
            'probs': probs,
          });
        } on FormatException catch (e) {
          responsePort?.send({
            'id': message.id,
            'type': 'format',
            'error': e.message,
          });
        } catch (e) {
          final inT = interpreter.getInputTensor(0);
          final outT = interpreter.getOutputTensor(0);
          responsePort?.send({
            'id': message.id,
            'type': 'error',
            'error': 'Gagal menjalankan inferensi TFLite: $e '
                '[in=${inT.shape}/${inT.type}/${inT.numBytes()}B, '
                'out=${outT.shape}/${outT.type}/${outT.numBytes()}B]',
          });
        }
      }
    }

    interpreter.close();
    commandPort.close();
  }
}
