package com.meteor.kikoeruflutter

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.ArrayDeque
import java.util.Locale

class LocalVideoFolderBridge(
    private val activity: Activity,
    messenger: BinaryMessenger
) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL_NAME = "com.meteor.kikoeruflutter/local_video_folder"
        const val REQUEST_CODE = 0x4C56
    }

    private data class PendingPick(val result: MethodChannel.Result)
    private data class PendingDirectory(val documentId: String, val relativeDirectory: String)

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private var pendingPick: PendingPick? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickFolder" -> pickFolder(result)
            "listVideos" -> listVideos(call, result)
            "releaseFolder" -> releaseFolder(call, result)
            else -> result.notImplemented()
        }
    }

    private fun pickFolder(result: MethodChannel.Result) {
        if (pendingPick != null) {
            result.error("already_active", "A local video folder picker is already active.", null)
            return
        }

        pendingPick = PendingPick(result)
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_PREFIX_URI_PERMISSION)
        }

        try {
            activity.startActivityForResult(intent, REQUEST_CODE)
        } catch (error: ActivityNotFoundException) {
            pendingPick = null
            result.error("picker_unavailable", error.message, null)
        } catch (error: Exception) {
            pendingPick = null
            result.error("picker_unavailable", error.message, null)
        }
    }

    fun handleActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE) return false

        val pending = pendingPick ?: return true
        val treeUri = data?.data
        if (resultCode != Activity.RESULT_OK || treeUri == null) {
            pendingPick = null
            pending.result.success(null)
            return true
        }

        Thread({
            try {
                if (!DocumentsContract.isTreeUri(treeUri)) {
                    throw IllegalArgumentException("The selected URI is not a document tree.")
                }
                val name = try {
                    queryDisplayName(rootDocumentUri(treeUri))
                        ?.takeIf { it.isNotBlank() }
                } catch (_: Exception) {
                    null
                } ?: fallbackDisplayName(treeUri)
                activity.contentResolver.takePersistableUriPermission(
                    treeUri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION
                )
                activity.runOnUiThread {
                    pendingPick = null
                    pending.result.success(
                        mapOf(
                            "id" to treeUri.toString(),
                            "name" to name
                        )
                    )
                }
            } catch (error: Exception) {
                activity.runOnUiThread {
                    pendingPick = null
                    pending.result.error("folder_access_failed", error.message, null)
                }
            }
        }, "local-video-folder-pick").start()

        return true
    }

    private fun listVideos(call: MethodCall, result: MethodChannel.Result) {
        val arguments = call.arguments as? Map<*, *>
        val id = arguments?.get("id") as? String
        val rawExtensions = arguments?.get("extensions") as? List<*>
        if (id.isNullOrBlank() || rawExtensions == null) {
            result.error("invalid_arguments", "id and extensions are required.", null)
            return
        }

        val treeUri = try {
            Uri.parse(id)
        } catch (error: Exception) {
            result.error("invalid_arguments", "Invalid tree URI.", null)
            return
        }
        if (treeUri.scheme != ContentResolver.SCHEME_CONTENT ||
            !DocumentsContract.isTreeUri(treeUri)
        ) {
            result.error("invalid_arguments", "id must be a content tree URI.", null)
            return
        }

        val extensions = rawExtensions
            .mapNotNull { it as? String }
            .map { it.trim().lowercase(Locale.ROOT).removePrefix(".") }
            .filter { it.isNotEmpty() }
            .toSet()
        if (extensions.isEmpty()) {
            result.success(emptyList<Map<String, Any>>())
            return
        }

        Thread({
            try {
                if (!hasPersistedReadPermission(treeUri)) {
                    throw SecurityException("The selected folder is no longer authorized.")
                }
                val videos = collectVideos(treeUri, extensions)
                activity.runOnUiThread {
                    result.success(videos)
                }
            } catch (error: SecurityException) {
                activity.runOnUiThread {
                    result.error("access_denied", error.message, null)
                }
            } catch (error: Exception) {
                activity.runOnUiThread {
                    result.error("list_failed", error.message, null)
                }
            }
        }, "local-video-list").start()
    }

    private fun releaseFolder(call: MethodCall, result: MethodChannel.Result) {
        val arguments = call.arguments as? Map<*, *>
        val id = arguments?.get("id") as? String
        if (id.isNullOrBlank()) {
            result.error("invalid_arguments", "id is required.", null)
            return
        }

        val treeUri = try {
            Uri.parse(id)
        } catch (error: Exception) {
            result.error("invalid_arguments", "Invalid tree URI.", null)
            return
        }
        if (treeUri.scheme != ContentResolver.SCHEME_CONTENT ||
            !DocumentsContract.isTreeUri(treeUri)
        ) {
            result.error("invalid_arguments", "id must be a content tree URI.", null)
            return
        }

        try {
            activity.contentResolver.releasePersistableUriPermission(
                treeUri,
                Intent.FLAG_GRANT_READ_URI_PERMISSION
            )
            result.success(null)
        } catch (_: SecurityException) {
            result.success(null)
        } catch (error: Exception) {
            result.error("release_failed", error.message, null)
        }
    }

    private fun collectVideos(
        treeUri: Uri,
        extensions: Set<String>
    ): List<Map<String, Any>> {
        val videos = mutableListOf<Map<String, Any>>()
        val pendingDirectories = ArrayDeque<PendingDirectory>()
        pendingDirectories.add(
            PendingDirectory(
                documentId = DocumentsContract.getTreeDocumentId(treeUri),
                relativeDirectory = ""
            )
        )

        while (pendingDirectories.isNotEmpty()) {
            val directory = pendingDirectories.removeFirst()
            val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(
                treeUri,
                directory.documentId
            )
            val cursor = activity.contentResolver.query(
                childrenUri,
                arrayOf(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID,
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME,
                    DocumentsContract.Document.COLUMN_MIME_TYPE,
                    DocumentsContract.Document.COLUMN_LAST_MODIFIED,
                    DocumentsContract.Document.COLUMN_SIZE
                ),
                null,
                null,
                null
            ) ?: throw IOException("Unable to read the selected folder.")

            cursor.use {
                val idColumn = it.getColumnIndexOrThrow(
                    DocumentsContract.Document.COLUMN_DOCUMENT_ID
                )
                val nameColumn = it.getColumnIndex(
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME
                )
                val mimeTypeColumn = it.getColumnIndex(
                    DocumentsContract.Document.COLUMN_MIME_TYPE
                )
                val modifiedColumn = it.getColumnIndex(
                    DocumentsContract.Document.COLUMN_LAST_MODIFIED
                )
                val sizeColumn = it.getColumnIndex(
                    DocumentsContract.Document.COLUMN_SIZE
                )

                while (it.moveToNext()) {
                    val documentId = it.getString(idColumn) ?: continue
                    val displayName = (
                        if (nameColumn >= 0 && !it.isNull(nameColumn)) {
                            it.getString(nameColumn)
                        } else {
                            null
                        }
                    )?.takeIf { value -> value.isNotBlank() }
                        ?: documentId.substringAfterLast('/')
                    val mimeType = if (mimeTypeColumn >= 0 && !it.isNull(mimeTypeColumn)) {
                        it.getString(mimeTypeColumn)
                    } else {
                        null
                    }

                    if (mimeType == DocumentsContract.Document.MIME_TYPE_DIR) {
                        pendingDirectories.add(
                            PendingDirectory(
                                documentId = documentId,
                                relativeDirectory = joinRelative(
                                    directory.relativeDirectory,
                                    displayName
                                )
                            )
                        )
                        continue
                    }

                    val extension = displayName.substringAfterLast('.', "")
                        .lowercase(Locale.ROOT)
                    if (extension !in extensions) continue

                    val modified = if (modifiedColumn >= 0 && !it.isNull(modifiedColumn)) {
                        it.getLong(modifiedColumn).coerceAtLeast(0L)
                    } else {
                        0L
                    }
                    val size = if (sizeColumn >= 0 && !it.isNull(sizeColumn)) {
                        it.getLong(sizeColumn).coerceAtLeast(0L)
                    } else {
                        0L
                    }
                    videos.add(
                        mapOf(
                            "name" to displayName,
                            "path" to DocumentsContract.buildDocumentUriUsingTree(
                                treeUri,
                                documentId
                            ).toString(),
                            "relativeDirectory" to directory.relativeDirectory,
                            "modified" to modified,
                            "size" to size
                        )
                    )
                }
            }
        }
        return videos
    }

    private fun hasPersistedReadPermission(treeUri: Uri): Boolean {
        val expected = treeUri.toString()
        return activity.contentResolver.persistedUriPermissions.any {
            it.isReadPermission && it.uri.toString() == expected
        }
    }

    private fun rootDocumentUri(treeUri: Uri): Uri {
        return DocumentsContract.buildDocumentUriUsingTree(
            treeUri,
            DocumentsContract.getTreeDocumentId(treeUri)
        )
    }

    private fun queryDisplayName(uri: Uri): String? {
        return try {
            activity.contentResolver.query(
                uri,
                arrayOf(DocumentsContract.Document.COLUMN_DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (!cursor.moveToFirst()) return@use null
                val column = cursor.getColumnIndex(
                    DocumentsContract.Document.COLUMN_DISPLAY_NAME
                )
                if (column < 0 || cursor.isNull(column)) null else cursor.getString(column)
            }
        } catch (_: Exception) {
            null
        }
    }

    private fun fallbackDisplayName(treeUri: Uri): String {
        val documentId = try {
            DocumentsContract.getTreeDocumentId(treeUri)
        } catch (_: Exception) {
            null
        }
        return documentId
            ?.substringAfterLast('/')
            ?.substringAfterLast(':')
            ?.takeIf { it.isNotBlank() }
            ?: "Selected folder"
    }

    private fun joinRelative(parent: String, child: String): String {
        return if (parent.isEmpty()) child else "$parent/$child"
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pendingPick = null
    }
}
