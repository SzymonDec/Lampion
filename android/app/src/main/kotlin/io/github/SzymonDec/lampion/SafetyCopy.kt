package io.github.SzymonDec.lampion

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.provider.MediaStore

/**
 * Writes a list to Documents/Lampion on the phone, instead of the older one with the same
 * name. The file stays there when Lampion is removed. This needs no permission.
 */
fun keepCopy(context: Context, name: String, contents: ByteArray) {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
        // Android 9 and older would ask for a permission. This folder goes with the app.
        context.getExternalFilesDir(null)?.resolve(name)?.writeBytes(contents)
        return
    }
    val files = context.contentResolver
    val all = MediaStore.Files.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
    val folder = "Documents/Lampion/"
    val old = files.query(
        all,
        arrayOf(MediaStore.MediaColumns._ID),
        "${MediaStore.MediaColumns.RELATIVE_PATH} = ? AND ${MediaStore.MediaColumns.DISPLAY_NAME} = ?",
        arrayOf(folder, name),
        null,
    )?.use { if (it.moveToFirst()) ContentUris.withAppendedId(all, it.getLong(0)) else null }
    val file = old ?: files.insert(
        all,
        ContentValues().apply {
            put(MediaStore.MediaColumns.RELATIVE_PATH, folder)
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, "text/csv")
        },
    )
    files.openOutputStream(file!!, "wt")!!.use { it.write(contents) }
}
