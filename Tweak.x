#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

// CẤU HÌNH
static NSString *gAPIKey = @"DÁN_API_KEY_GOOGLE_CỦA_BẠN_VÀO_ĐÂY";
static NSString *gTargetLanguage = @"vi";

// Hàm dịch
static void TranslateText(NSString *text, void(^completion)(NSString *)) {
    if (!text || text.length == 0) { completion(nil); return; }
    
    NSString *urlStr = [NSString stringWithFormat:@"https://translation.googleapis.com/language/translate/v2?key=%@", gAPIKey];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    
    NSDictionary *body = @{@"q": text, @"target": gTargetLanguage, @"format": @"text"};
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (data && !error) {
            NSDictionary *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSString *translated = json[@"data"][@"translations"][0][@"translatedText"];
            if (translated) {
                dispatch_async(dispatch_get_main_queue(), ^{ completion(translated); });
                return;
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{ completion(nil); });
    }] resume];
}

// Hook vào UILabel để dịch chữ (Ví dụ)
%hook UILabel
- (void)setText:(NSString *)text {
    if (text.length > 2) {
        TranslateText(text, ^(NSString *translated) {
            if (translated) {
                %orig(translated);
            } else {
                %orig(text);
            }
        });
    } else {
        %orig(text);
    }
}
%end
