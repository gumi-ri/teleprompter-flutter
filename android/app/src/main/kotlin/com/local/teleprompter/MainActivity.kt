package com.local.teleprompter

import android.Manifest
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import android.util.Log
import com.k2fsa.sherpa.onnx.OnlineModelConfig
import com.k2fsa.sherpa.onnx.OnlineRecognizer
import com.k2fsa.sherpa.onnx.OnlineRecognizerConfig
import com.k2fsa.sherpa.onnx.OnlineStream
import com.k2fsa.sherpa.onnx.OnlineTransducerModelConfig
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.math.max

/**
 * 离线流式 ASR（sherpa-onnx，自带 zipformer 中文模型，不依赖 MIUI/系统语音服务）。
 * Flutter 侧通过 tp/asr 通道控制，事件回传 partial / final / error / state。
 *
 * 链路：AudioRecord(16kHz/单声道/PCM16) → OnlineStream.acceptWaveform(FloatArray)
 *      → OnlineRecognizer.decode → isEndpoint 断句 → partial/final 事件。
 */
class MainActivity : FlutterActivity() {
    private val tag = "TpAsr"
    private val modelDir = "sherpa-zh"
    private val sampleRate = 16000
    private var channel: MethodChannel? = null
    private var recognizer: OnlineRecognizer? = null
    private var stream: OnlineStream? = null
    private var audio: AudioRecord? = null
    private var worker: Thread? = null
    private var loading = false
    private var want = false
    private val main = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tp/asr")
        channel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(true)
                "diag" -> result.success(diag())
                "start" -> {
                    want = true
                    if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                        requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 21)
                        result.success(true)
                    } else {
                        result.success(startEngine())
                    }
                }
                "stop" -> {
                    want = false
                    stopCapture()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun emit(kind: String, text: String) {
        main.post { channel?.invokeMethod("event", mapOf("kind" to kind, "text" to text)) }
    }

    private fun diag(): Map<String, Any?> = mapOf(
        "engine" to "sherpa-onnx",
        "model" to "streaming-zipformer-zh-int8-2025-06-30",
        "ready" to (recognizer != null),
        "loading" to loading,
    )

    // ---------------- 引擎 ----------------

    private fun startEngine(): Boolean {
        if (recognizer != null) {
            startCapture()
            return true
        }
        if (loading) return true
        loading = true
        emit("state", "loading")
        Log.d(tag, "loading sherpa model from assets/$modelDir")
        Thread({
            try {
                val config = OnlineRecognizerConfig(
                    modelConfig = OnlineModelConfig(
                        transducer = OnlineTransducerModelConfig(
                            encoder = "$modelDir/encoder.int8.onnx",
                            decoder = "$modelDir/decoder.onnx",
                            joiner = "$modelDir/joiner.int8.onnx",
                        ),
                        tokens = "$modelDir/tokens.txt",
                        modelType = "zipformer2",
                        numThreads = 2,
                    ),
                    enableEndpoint = true,
                    // 口音/环境噪声下 beam search 比 greedy 稳，错字更少
                    decodingMethod = "modified_beam_search",
                    maxActivePaths = 4,
                )
                val r = OnlineRecognizer(assets, config)
                main.post {
                    loading = false
                    if (isFinishing) {
                        try {
                            r.release()
                        } catch (_: Exception) {
                        }
                        return@post
                    }
                    recognizer = r
                    Log.d(tag, "sherpa recognizer ready")
                    emit("state", "ready")
                    if (want) startCapture()
                }
            } catch (e: Throwable) {
                Log.w(tag, "sherpa init failed", e)
                main.post {
                    loading = false
                    want = false
                    emit("error", "离线识别引擎初始化失败：${e.message}")
                }
            }
        }, "tp-asr-init").start()
        return true
    }

    // ---------------- 采集 ----------------

    private fun startCapture() {
        val r = recognizer
        if (r == null) {
            emit("error", "识别模型还没准备好")
            return
        }
        if (audio != null) return
        val minBuf = AudioRecord.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        val bufBytes = max(minBuf * 2, 6400)
        val ar = try {
            AudioRecord(
                MediaRecorder.AudioSource.VOICE_RECOGNITION,
                sampleRate,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                bufBytes,
            )
        } catch (e: Exception) {
            Log.w(tag, "AudioRecord create failed", e)
            emit("error", "麦克风初始化失败：${e.message}")
            return
        }
        if (ar.state != AudioRecord.STATE_INITIALIZED) {
            try {
                ar.release()
            } catch (_: Exception) {
            }
            emit("error", "麦克风不可用（可能被其他 App 占用或被系统限制）")
            return
        }
        val s = r.createStream()
        ar.startRecording()
        audio = ar
        stream = s
        emit("state", "listening")
        Log.d(tag, "capture started")
        val t = Thread({
            val shorts = ShortArray(1600)
            var last = ""
            try {
                while (want) {
                    val n = ar.read(shorts, 0, shorts.size)
                    if (n <= 0) continue
                    val f = FloatArray(n)
                    for (i in 0 until n) f[i] = shorts[i] / 32768.0f
                    s.acceptWaveform(f, sampleRate)
                    while (r.isReady(s)) r.decode(s)
                    val text = try {
                        r.getResult(s).text
                    } catch (_: Exception) {
                        ""
                    }
                    if (r.isEndpoint(s)) {
                        if (text.isNotBlank()) {
                            emit("final", text)
                            last = ""
                        }
                        r.reset(s)
                    } else if (text.isNotBlank() && text != last) {
                        last = text
                        emit("partial", text)
                    }
                }
            } catch (e: Exception) {
                Log.w(tag, "capture loop failed", e)
                emit("error", "识别过程出错：${e.message}")
            } finally {
                try {
                    ar.stop()
                } catch (_: Exception) {
                }
                try {
                    ar.release()
                } catch (_: Exception) {
                }
                if (audio === ar) audio = null
            }
        }, "tp-asr-capture")
        worker = t
        t.start()
    }

    private fun stopCapture() {
        want = false
        val t = worker
        worker = null
        try {
            t?.join(1200)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
        val s = stream
        stream = null
        val r = recognizer
        if (s != null && r != null) {
            val text = try {
                r.getResult(s).text
            } catch (_: Exception) {
                ""
            }
            if (text.isNotBlank()) emit("final", text)
            try {
                s.release()
            } catch (_: Exception) {
            }
        }
        val ar = audio
        audio = null
        try {
            ar?.release()
        } catch (_: Exception) {
        }
        emit("state", "stopped")
        Log.d(tag, "capture stopped")
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != 21) return
        if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            if (want) startEngine()
        } else {
            want = false
            emit("error", "麦克风权限被拒绝，ASR 不可用")
        }
    }

    override fun onDestroy() {
        want = false
        stopCapture()
        try {
            recognizer?.release()
        } catch (_: Exception) {
        }
        recognizer = null
        super.onDestroy()
    }
}
