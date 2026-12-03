package com.example.remotecontrol

import android.content.ContentProvider
import android.content.ContentValues
import android.net.Uri

/// 会话状态 Provider 占位：后续可向 UI 暴露连接状态、最近端点与错误信息。
/// 当前不写真实数据库，仅保留标准 Android Provider 组件边界。
class SessionProvider : ContentProvider() {
    override fun onCreate(): Boolean = true

    override fun query(
        uri: Uri,
        projection: Array<String>?,
        selection: String?,
        selectionArgs: Array<String>?,
        sortOrder: String?
    ) = null

    override fun getType(uri: Uri): String? = null

    override fun insert(uri: Uri, values: ContentValues?): Uri? = uri

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<String>?): Int = 0

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<String>?
    ): Int = 0
}
