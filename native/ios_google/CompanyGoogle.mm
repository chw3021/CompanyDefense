// Godot 4.7.2 iOS 정적 플러그인. Xcode 설정과 실기기 점검 방법은 docs/ios-login.md 참고.
@import GoogleSignIn;
#import "drivers/apple_embedded/app_delegate_service.h"
#import "drivers/apple_embedded/godot_app_delegate.h"
#import "drivers/apple_embedded/godot_view_controller.h"

#include "core/config/engine.h"
#include "core/object/class_db.h"

// Godot의 기존 앱 델리게이트와 장면 델리게이트를 유지한다.
@interface CompanyGoogleURLs : NSObject <UIApplicationDelegate, UIWindowSceneDelegate>
@end

@implementation CompanyGoogleURLs
- (BOOL)application:(UIApplication *)app openURL:(NSURL *)url
            options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    return [GIDSignIn.sharedInstance handleURL:url];
}

- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)contexts API_AVAILABLE(ios(13.0)) {
    for (UIOpenURLContext *context in contexts) {
        if ([GIDSignIn.sharedInstance handleURL:context.URL]) {
            break;
        }
    }
}
@end

class CompanyGoogle : public Object {
    GDCLASS(CompanyGoogle, Object);

protected:
    static void _bind_methods() {
        ClassDB::bind_method(D_METHOD("signIn", "web_client_id"), &CompanyGoogle::sign_in);
        ADD_SIGNAL(MethodInfo("sign_in_finished", PropertyInfo(Variant::STRING, "id_token"),
                PropertyInfo(Variant::STRING, "error")));
    }

public:
    void sign_in(const String &web_client_id);
};

static CompanyGoogle *provider = nullptr;
static uint64_t generation = 0;
static bool busy = false;

static bool has_redirect_scheme(NSString *client) {
    NSString *scheme = [[[[client componentsSeparatedByString:@"."] reverseObjectEnumerator] allObjects]
            componentsJoinedByString:@"."];
    for (NSDictionary *urlType in [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleURLTypes"]) {
        if ([urlType[@"CFBundleURLSchemes"] containsObject:scheme]) {
            return true;
        }
    }
    return false;
}

static void finish_login(uint64_t request, NSString *token, const char *error) {
    if (!provider || request != generation || !busy) {
        return;
    }
    busy = false;
    provider->emit_signal("sign_in_finished", token.length ? String::utf8(token.UTF8String) : String(), String(error));
}

void CompanyGoogle::sign_in(const String &web_client_id) {
    if (busy) {
        return;
    }
    busy = true;
    const uint64_t request = ++generation;
    NSString *server = [NSString stringWithUTF8String:web_client_id.utf8().get_data()];
    // 호출 후 GDScript가 신호를 구독하므로 설정 오류도 다음 메인 큐에서 전달한다.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!provider || request != generation) {
            return;
        }
        GIDSignIn *google = GIDSignIn.sharedInstance;
        GIDConfiguration *config = google.configuration;
        if (!config.clientID.length || !server.length || ![server isEqualToString:config.serverClientID]
                || !has_redirect_scheme(config.clientID)) {
            finish_login(request, nil, "configuration");
            return;
        }
        UIViewController *presenter = GDTAppDelegateService.viewController;
        if (!presenter.viewIfLoaded.window || presenter.presentedViewController) {
            finish_login(request, nil, "presentation");
            return;
        }
        [google signInWithPresentingViewController:presenter completion:^(GIDSignInResult *result, NSError *error) {
            NSString *token = error ? nil : result.user.idToken.tokenString;
            // 후속 세션 관리는 Firebase에서 맡는다. 네이티브 Google 계정 상태를 따로 복원하지 않는다.
            [google signOut];
            finish_login(request, token, token.length ? "" : "cancelled_or_failed");
        }];
    });
}

void company_google_init() {
    if (provider) {
        return;
    }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [GDTApplicationDelegate addService:[CompanyGoogleURLs new]];
    });
    provider = memnew(CompanyGoogle);
    Engine::get_singleton()->add_singleton(Engine::Singleton("CompanyGoogle", provider));
}

void company_google_deinit() {
    ++generation;
    busy = false;
    if (provider) {
        if (Engine::get_singleton()) {
            Engine::get_singleton()->remove_singleton("CompanyGoogle");
        }
        memdelete(provider);
        provider = nullptr;
    }
}
