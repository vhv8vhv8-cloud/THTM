#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <substrate.h>

// ================= KHAI BÁO BIẾN TOÀN CỤC =================
// (Các biến này code của bạn có dùng nhưng chưa khai báo)
static BOOL gEnabled = YES;
static NSString *gAPIKey = @"DÁN_API_KEY_GOOGLE_CỦA_BẠN_VÀO_ĐÂY"; // <-- Sửa ở đây
static NSString *gTargetLanguage = @"vi";
static NSURLSession *gSession = nil;
static NSCache<NSString *, NSString *> *gCache = nil;

// ================= CÁC HÀM HỖ TRỢ =================

static void THTMLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"[THTM] %@", message);
}

static BOOL THTMIsValidText(NSString *text) {
    if (!text || text.length == 0) return NO;
    // Bỏ qua các chuỗi toàn khoảng trắng hoặc ký tự đặc biệt
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length < 2) return NO;
    return YES;
}

static NSString *THTMCacheKey(NSString *source) {
    // Đảm bảo cache phân biệt ngôn ngữ đích
    return [NSString stringWithFormat:@"%@|%@", gTargetLanguage, source];
}

// ================= HÀM DỊCH CỦA BẠN (ĐÃ FIX LỖI NHỎ) =================

static void THTMTranslateText(NSString *source, void (^completion)(NSString *)) {
    if (!completion) return;
    if (!gEnabled || !gAPIKey.length || !THTMIsValidText(source)) {
        completion(nil);
        return;
    }
    
    NSString *cacheKey = THTMCacheKey(source);
    NSString *cached = [gCache objectForKey:cacheKey];
    if (cached.length) {
        completion(cached);
        return;
    }

    // Dùng POST + JSON
    NSString *baseURL = @"https://translation.googleapis.com/language/translate/v2";
    NSString *urlString = [NSString stringWithFormat:@"%@?key=%@", baseURL, gAPIKey];
    NSURL *url = [NSURL URLWithString:urlString];
    
    if (!url) {
        THTMLog(@"❌ URL không hợp lệ");
        completion(nil);
        return;
    }

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.HTTPMethod = @"POST";
    [request setValue:@"application/json; charset=utf-8" forHTTPHeaderField:@"Content-Type"];
    
    NSDictionary *bodyDict = @{
        @"q": source,
        @"target": gTargetLanguage,
        @"format": @"text"
    };
    
    NSError *jsonError = nil;
    request.HTTPBody = [NSJSONSerialization dataWithJSONObject:bodyDict options:0 error:&jsonError];
    
    if (jsonError) {
        THTMLog(@"❌ Lỗi tạo JSON: %@", jsonError.localizedDescription);
        completion(nil);
        return;
    }

    THTMLog(@"📤 Đang dịch: '%@'", source.length > 50 ? [[source substringToIndex:50] stringByAppendingString:@"..."] : source);
    
    [[[gSession dataTaskWithRequest:request completionHandler:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
        if (error) {
            THTMLog(@"❌ Lỗi mạng: %@ — Mã: %ld", error.localizedDescription, (long)error.code);
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
            return;
        }
        
        NSInteger statusCode = response.statusCode;
        THTMLog(@"📥 Mã trạng thái: %ld", (long)statusCode);
        
        if (statusCode != 200) {
            NSString *respStr = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            THTMLog(@"⚠️ Phản hồi lỗi: %@", respStr);
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
            return;
        }
        
        if (!data) {
            THTMLog(@"❌ Không có dữ liệu trả về");
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
            return;
        }
        
        NSError *parseError = nil;
        NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&parseError];
        
        if (parseError) {
            THTMLog(@"❌ Lỗi phân tích JSON: %@", parseError.localizedDescription);
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
            return;
        }
        
        NSDictionary *apiError = json[@"error"];
        if (apiError) {
            THTMLog(@"❌ Lỗi API: %@ (%ld)", apiError[@"message"], [apiError[@"code"] integerValue]);
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
            return;
        }
        
        NSArray *translations = json[@"data"][@"translations"];
        if (!translations || translations.count == 0) {
            THTMLog(@"⚠️ Không có bản dịch nào");
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
            return;
        }
        
        NSString *translatedText = translations[0][@"translatedText"];
        if (!translatedText || translatedText.length == 0) {
            THTMLog(@"⚠️ Bản dịch rỗng");
            dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
            return;
        }
        
        THTMLog(@"✅ Dịch thành công: '%@'", translatedText);
        [gCache setObject:translatedText forKey:cacheKey];
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(translatedText);
        });
    }] resume];
}

// ================= KHỞI TẠO VÀ HOOK =================

%ctor {
    @autoreleasepool {
        // Khởi tạo Session và Cache (bắt buộc phải có để code của bạn không bị crash nil)
        NSURLSessionConfiguration *config = [NSURLSessionConfiguration defaultSessionConfiguration];
        config.timeoutIntervalForRequest = 15.0;
        gSession = [NSURLSession sessionWithConfiguration:config];
        gCache = [[NSCache alloc] init];
        
        THTMLog(@"🚀 THTM Translate Tweak Loaded");
    }
}

// Hook thử nghiệm vào UILabel để dịch chữ
%hook UILabel
- (void)setText:(NSString *)text {
    if (gEnabled && THTMIsValidText(text)) {
        THTMTranslateText(text, ^(NSString *translated) {
            if (translated) {
                %orig(translated); // Hiển thị bản dịch
            } else {
                %orig(text); // Lỗi thì hiện chữ gốc
            }
        });
    } else {
        %orig(text);
    }
}
%end