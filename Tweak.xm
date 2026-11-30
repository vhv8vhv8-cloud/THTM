#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <substrate.h>

// Tự động dịch sang Tiếng Việt
static NSString *gTargetLanguage = @"vi";

static void THTMTranslateText(NSString *source, void (^completion)(NSString *)) {
    if (!completion || source.length < 2) { completion(nil); return; }
    
    // Sử dụng API ẩn của Google Translate (Miễn phí, không cần Key)
    NSString *encodedText = [source stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSString *urlStr = [NSString stringWithFormat:@"https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=%@&dt=t&q=%@", gTargetLanguage, encodedText];
    
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:urlStr]];
    req.HTTPMethod = @"GET";
    [req setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X)" forHTTPHeaderField:@"User-Agent"];
    
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (data && !error) {
                NSError *jsonErr;
                NSArray *jsonArray = [NSJSONSerialization JSONObjectWithData:data options:0 error:&jsonErr];
                
                // Parse kết quả trả về của Google
                if (!jsonErr && jsonArray.count > 0 && [jsonArray[0] isKindOfClass:[NSArray class]]) {
                    NSArray *sentences = jsonArray[0];
                    NSMutableString *translatedResult = [NSMutableString string];
                    
                    for (NSArray *sentence in sentences) {
                        if (sentence.count > 0 && [sentence[0] isKindOfClass:[NSString class]]) {
                            [translatedResult appendString:sentence[0]];
                        }
                    }
                    
                    if (translatedResult.length > 0) {
                        completion(translatedResult);
                        return;
                    }
                }
            }
            completion(nil);
        });
    }] resume];
}

%hook UILabel
- (void)setText:(NSString *)text {
    // Chỉ dịch những câu dài hơn 2 ký tự
    if (text.length > 2) {
        THTMTranslateText(text, ^(NSString *translated) {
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