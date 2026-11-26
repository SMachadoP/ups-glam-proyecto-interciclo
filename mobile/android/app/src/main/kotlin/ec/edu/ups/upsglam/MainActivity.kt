package ec.edu.ups.upsglam

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var png: ByteArray? = null
    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "upsglam/files").setMethodCallHandler { call, result ->
            if (call.method != "savePng") { result.notImplemented(); return@setMethodCallHandler }
            if (pending != null) { result.error("busy", "Hay un guardado en curso", null); return@setMethodCallHandler }
            val data = call.argument<ByteArray>("bytes")
            if (data == null) { result.error("data", "PNG vacío", null); return@setMethodCallHandler }
            pending = result
            png = data
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/png"
                putExtra(Intent.EXTRA_TITLE, call.argument<String>("name") ?: "upsglam.png")
            }
            try { startActivityForResult(intent, 7241) }
            catch (e: Exception) { pending = null; png = null; result.error("save", e.message, null) }
        }
    }
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 7241) return
        val result = pending ?: return
        val bytes = png
        val uri = data?.data
        pending = null
        png = null
        if (resultCode != Activity.RESULT_OK || uri == null || bytes == null) { result.success(false); return }
        Thread {
            try {
                val stream = contentResolver.openOutputStream(uri) ?: throw IllegalStateException("No se pudo abrir el archivo")
                stream.use { it.write(bytes) }
                runOnUiThread { result.success(true) }
            } catch (e: Exception) { runOnUiThread { result.error("save", e.message, null) } }
        }.start()
    }
}
