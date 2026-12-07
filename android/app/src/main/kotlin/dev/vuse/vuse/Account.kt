package dev.vuse.vuse

import android.app.Activity
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import androidx.credentials.ClearCredentialStateRequest
import androidx.credentials.CredentialManager
import androidx.credentials.CredentialManagerCallback
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.GetCredentialResponse
import androidx.credentials.exceptions.ClearCredentialException
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import androidx.credentials.exceptions.GetCredentialProviderConfigurationException
import androidx.credentials.exceptions.GetCredentialUnsupportedException
import androidx.credentials.exceptions.NoCredentialException
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor

class Account(private val activity: Activity, messenger: BinaryMessenger) {
    private val main = Handler(Looper.getMainLooper())
    private val executor = Executor { task -> main.post(task) }
    private val manager = CredentialManager.create(activity)
    private val channel = MethodChannel(messenger, CHANNEL)
    private var pending: CancellationSignal? = null

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "signIn" -> {
                    val clientId = call.argument<String>("clientId")
                    when {
                        pending != null -> result.error("busy", null, null)
                        clientId.isNullOrBlank() -> result.error("not_configured", null, null)
                        else -> signIn(clientId, result)
                    }
                }
                "signOut" -> signOut(result)
                else -> result.notImplemented()
            }
        }
    }

    private fun signIn(clientId: String, result: MethodChannel.Result) {
        val request = GetCredentialRequest.Builder()
            .addCredentialOption(GetSignInWithGoogleOption.Builder(clientId).build())
            .build()
        val signal = CancellationSignal()
        pending = signal
        try {
            manager.getCredentialAsync(
                activity,
                request,
                signal,
                executor,
                object : CredentialManagerCallback<GetCredentialResponse, GetCredentialException> {
                    override fun onResult(response: GetCredentialResponse) {
                        if (pending !== signal) return
                        pending = null
                        val credential = response.credential
                        if (credential !is CustomCredential ||
                            credential.type != GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL
                        ) {
                            result.error("failed", null, null)
                            return
                        }
                        val google = runCatching { GoogleIdTokenCredential.createFrom(credential.data) }.getOrNull()
                        if (google == null) {
                            result.error("failed", null, null)
                            return
                        }
                        result.success(
                            mapOf(
                                "idToken" to google.idToken,
                                "email" to google.id,
                                "name" to (google.displayName ?: ""),
                            ),
                        )
                    }

                    override fun onError(e: GetCredentialException) {
                        if (pending !== signal) return
                        pending = null
                        result.error(code(e), null, null)
                    }
                },
            )
        } catch (error: Exception) {
            pending = null
            result.error("unavailable", null, null)
        }
    }

    private fun code(error: GetCredentialException): String {
        val text = listOfNotNull(error.message, error.errorMessage?.toString()).joinToString(" ")
        return when {
            text.contains("28444") || text.contains("Developer console", ignoreCase = true) -> "not_configured"
            error is GetCredentialCancellationException -> "cancelled"
            error is NoCredentialException -> "no_account"
            error is GetCredentialProviderConfigurationException -> "unavailable"
            error is GetCredentialUnsupportedException -> "unavailable"
            else -> "failed"
        }
    }

    private fun signOut(result: MethodChannel.Result) {
        try {
            manager.clearCredentialStateAsync(
                ClearCredentialStateRequest(),
                null,
                executor,
                object : CredentialManagerCallback<Void?, ClearCredentialException> {
                    override fun onResult(response: Void?) {
                        result.success(null)
                    }

                    override fun onError(e: ClearCredentialException) {
                        result.success(null)
                    }
                },
            )
        } catch (error: Exception) {
            result.success(null)
        }
    }

    fun destroy() {
        pending?.cancel()
        pending = null
        channel.setMethodCallHandler(null)
    }

    private companion object {
        const val CHANNEL = "dev.vuse.vuse/account"
    }
}
