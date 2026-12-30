package io.github.chw3021.companydefense.signin;

import android.app.Activity;
import android.content.MutableContextWrapper;
import android.os.CancellationSignal;
import android.os.Handler;
import android.os.Looper;

import androidx.credentials.ClearCredentialStateRequest;
import androidx.credentials.Credential;
import androidx.credentials.CredentialManager;
import androidx.credentials.CredentialManagerCallback;
import androidx.credentials.CustomCredential;
import androidx.credentials.GetCredentialRequest;
import androidx.credentials.GetCredentialResponse;
import androidx.credentials.exceptions.ClearCredentialException;
import androidx.credentials.exceptions.GetCredentialCancellationException;
import androidx.credentials.exceptions.GetCredentialException;
import androidx.credentials.exceptions.NoCredentialException;

import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption;
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential;

import org.godotengine.godot.Godot;
import org.godotengine.godot.plugin.GodotPlugin;
import org.godotengine.godot.plugin.SignalInfo;
import org.godotengine.godot.plugin.UsedByGodot;

import java.util.Collections;
import java.util.Set;

/** Explicit account selection for both sign-in and deletion reauthentication. */
public final class CompanyGoogle extends GodotPlugin {
    private static final SignalInfo FINISHED =
            new SignalInfo("sign_in_finished", String.class, String.class);
    private static final String FAILED = "Google 계정을 확인하지 못했습니다. 다시 시도해 주세요.";
    private static final long TIMEOUT_MS = 120_000;

    // All state changes and callbacks are serialized on the Android UI thread.
    private final Handler main = new Handler(Looper.getMainLooper());
    private CancellationSignal pending;
    private boolean destroyed;
    private final Runnable timeout = () -> {
        CancellationSignal current = pending;
        if (current != null) {
            finish(current, "", "Google 로그인 시간이 초과되었습니다. 다시 시도해 주세요.");
            current.cancel();
        }
    };

    public CompanyGoogle(Godot godot) {
        super(godot);
    }

    @Override
    public String getPluginName() {
        return "CompanyGoogle";
    }

    @Override
    public Set<SignalInfo> getPluginSignals() {
        return Collections.singleton(FINISHED);
    }

    @UsedByGodot
    public void signIn(String webClientId) {
        // Always deliver the result asynchronously, including configuration errors.
        main.post(() -> begin(webClientId));
    }

    private void begin(String webClientId) {
        if (destroyed || pending != null) return;
        Activity activity = getActivity();
        if (activity == null || activity.isFinishing()) {
            emitSignal(FINISHED, "", FAILED);
            return;
        }
        if (webClientId == null || webClientId.trim().isEmpty()) {
            emitSignal(FINISHED, "", "Google 로그인 설정을 확인해 주세요.");
            return;
        }

        CancellationSignal current = new CancellationSignal();
        pending = current;
        main.postDelayed(timeout, TIMEOUT_MS);
        try {
            GetCredentialRequest request = new GetCredentialRequest.Builder()
                    .addCredentialOption(new GetSignInWithGoogleOption.Builder(webClientId.trim()).build())
                    .build();
            CredentialManager.create(activity.getApplicationContext()).getCredentialAsync(
                    new MutableContextWrapper(activity), request, current, main::post,
                    new CredentialManagerCallback<GetCredentialResponse, GetCredentialException>() {
                        @Override
                        public void onResult(GetCredentialResponse response) {
                            if (pending != current) return;
                            String token = extractIdToken(response);
                            finish(current, token, token.isEmpty() ? FAILED : "");
                        }

                        @Override
                        public void onError(GetCredentialException error) {
                            String message = FAILED;
                            if (error instanceof GetCredentialCancellationException) {
                                message = "Google 로그인을 취소했습니다.";
                            } else if (error instanceof NoCredentialException) {
                                message = "기기의 Google 계정과 Google Play 서비스를 확인해 주세요.";
                            }
                            finish(current, "", message);
                        }
                    });
        } catch (RuntimeException ignored) {
            finish(current, "", FAILED);
        }
    }

    private static String extractIdToken(GetCredentialResponse response) {
        try {
            Credential credential = response.getCredential();
            if (credential instanceof CustomCredential
                    && GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL.equals(credential.getType())) {
                return GoogleIdTokenCredential.createFrom(credential.getData()).getIdToken();
            }
        } catch (Exception ignored) {
            // Do not log or propagate credential data or provider exception details.
        }
        return "";
    }

    private void finish(CancellationSignal current, String idToken, String error) {
        if (pending != current || destroyed) return;
        pending = null;
        main.removeCallbacks(timeout);
        emitSignal(FINISHED, idToken, error);
    }

    @UsedByGodot
    public void clearCredentialState() {
        main.post(() -> {
            Activity activity = getActivity();
            if (destroyed || activity == null) return;
            try {
                CredentialManager.create(activity.getApplicationContext()).clearCredentialStateAsync(
                        new ClearCredentialStateRequest(), null, main::post,
                        new CredentialManagerCallback<Void, ClearCredentialException>() {
                            @Override public void onResult(Void unused) {}
                            @Override public void onError(ClearCredentialException ignored) {}
                        });
            } catch (RuntimeException ignored) {
                // Local sign-out remains valid even if the provider is unavailable.
            }
        });
    }

    @Override
    public void onMainDestroy() {
        destroyed = true;
        main.removeCallbacks(timeout);
        if (pending != null) {
            pending.cancel();
            pending = null;
        }
        super.onMainDestroy();
    }
}
