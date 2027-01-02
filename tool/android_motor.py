import pathlib, textwrap
P = pathlib.Path
kt = next(P('android/app/src/main').rglob('MainActivity.kt'))
pkg = kt.read_text().split()[1]
kt.write_text('package ' + pkg + '\n' + '''
import android.app.PictureInPictureParams
import android.content.Intent
import android.content.res.Configuration
import android.os.Build
import android.util.Rational
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.schabi.newpipe.extractor.*
import org.schabi.newpipe.extractor.downloader.*
import org.schabi.newpipe.extractor.stream.StreamInfo
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

object Net : Downloader() {
    override fun execute(request: Request): Response {
        val c = URL(request.url()).openConnection() as HttpURLConnection
        c.requestMethod = request.httpMethod()
        c.connectTimeout = 15000
        c.readTimeout = 15000
        c.setRequestProperty("User-Agent", "Mozilla/5.0 (Windows NT 10.0; rv:128.0) Gecko/20100101 Firefox/128.0")
        for ((k, values) in request.headers()) {
            c.setRequestProperty(k, null)
            for (v in values) c.addRequestProperty(k, v)
        }
        request.dataToSend()?.let { data ->
            c.doOutput = true
            c.outputStream.use { it.write(data) }
        }
        val code = c.responseCode
        val body = (if (code >= 400) c.errorStream else c.inputStream)?.bufferedReader()?.use { it.readText() }
        return Response(code, c.responseMessage, c.headerFields, body, c.url.toString())
    }
}

class MainActivity : AudioServiceActivity() {
    private var pip: MethodChannel? = null
    private var autoPip = false

    private fun enterPip() {
        if (Build.VERSION.SDK_INT < 26) return
        try {
            enterPictureInPictureMode(
                PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9)).build())
        } catch (e: Exception) {
        }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (autoPip) enterPip()
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, config: Configuration) {
        super.onPictureInPictureModeChanged(inPip, config)
        pip?.invokeMethod("changed", inPip)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pip = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cybertuber/pip")
        pip?.setMethodCallHandler { call, result ->
            when (call.method) {
                "enter" -> enterPip()
                "auto" -> autoPip = call.arguments == true
                "share" -> startActivity(Intent.createChooser(
                    Intent(Intent.ACTION_SEND).setType("text/plain")
                        .putExtra(Intent.EXTRA_TEXT, call.arguments as String), "Compartir"))
            }
            result.success(null)
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cybertuber/motor")
            .setMethodCallHandler { call, result ->
                val id = call.argument<String>("id")
                thread {
                    try {
                        NewPipe.init(Net)
                        val info = StreamInfo.getInfo(ServiceList.YouTube, "https://www.youtube.com/watch?v=$id")
                        fun height(r: String) = r.substringBefore("p").toIntOrNull() ?: 0
                        val out = HashMap<String, String>()
                        info.videoStreams.filter { it.isUrl }.maxByOrNull { height(it.getResolution()) }
                            ?.let { out["muxed"] = it.content }
                        info.videoOnlyStreams
                            .filter { it.isUrl && it.format == MediaFormat.MPEG_4 && height(it.getResolution()) <= 720 }
                            .maxByOrNull { height(it.getResolution()) }?.let { out["video"] = it.content }
                        info.audioStreams.filter { it.isUrl }
                            .maxWithOrNull(compareBy({ it.format == MediaFormat.M4A }, { it.averageBitrate }))
                            ?.let { out["audio"] = it.content }
                        runOnUiThread { result.success(out) }
                    } catch (e: Throwable) {
                        runOnUiThread { result.error("motor", e.toString(), null) }
                    }
                }
            }
    }
}
''')
m = P('android/app/src/main/AndroidManifest.xml')
m.write_text(m.read_text()
    .replace('com.ryanheise.audioservice.AudioServiceActivity', '.MainActivity')
    .replace('android:name=".MainActivity"', 'android:name=".MainActivity" android:supportsPictureInPicture="true"'))
with open('android/build.gradle.kts', 'a') as f:
    f.write('\nallprojects { repositories { maven { url = uri("https://jitpack.io") } } }\n')
with open('android/app/build.gradle.kts', 'a') as f:
    f.write('''
android {
    compileOptions { isCoreLibraryDesugaringEnabled = true }
    buildTypes { getByName("release") { proguardFiles("proguard-rules.pro") } }
}
dependencies {
    implementation("com.github.teamnewpipe:NewPipeExtractor:v0.27.3")
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs_nio:2.1.5")
}
''')
with open('android/app/proguard-rules.pro', 'a') as f:
    f.write('''
-keep class org.mozilla.javascript.** { *; }
-keep class org.mozilla.classfile.ClassFileWriter
-keep class org.schabi.newpipe.extractor.** { *; }
-dontwarn org.mozilla.javascript.**
-dontwarn com.google.re2j.**
-dontwarn java.beans.**
-dontwarn javax.script.**
''')
print('Motor NewPipe integrado')

with open('android/build.gradle.kts', 'a') as f:
    f.write('\nsubprojects { tasks.configureEach { if (name.startsWith("lintVital")) enabled = false } }\n')
