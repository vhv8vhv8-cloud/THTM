#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

#pragma mark - Configuration

static NSString * const THTMPrefsPath =
@"/var/mobile/Library/Preferences/com.thtm.tweak.plist";

static NSInteger const THTMButtonTag = 0x5448544D;

static char THTMLabelSourceKey;
static char THTMLabelTranslatedKey;

static char THTMFieldSourceKey;
static char THTMFieldTranslatedKey;

static char THTMTextViewSourceKey;
static char THTMTextViewTranslatedKey;

static char THTMButtonSourceKeys[3];
static char THTMButtonTranslatedKeys[3];

static BOOL gEnabled = YES;

static NSString *gAPIKey = nil;
static NSString *gTargetLanguage = @"vi";

static NSCache<NSString *, NSString *> *gCache = nil;
static NSURLSession *gSession = nil;

#define THTMLog(fmt, ...) \
NSLog(@"[THTM] " fmt, ##__VA_ARGS__)

#pragma mark - Preferences

static void THTMLoadPreferences(void) {

    NSDictionary *prefs =
    [NSDictionary dictionaryWithContentsOfFile:THTMPrefsPath];

    if (![prefs isKindOfClass:NSDictionary.class]) {
        THTMLog(@"Preferences not found.");
        return;
    }

    id enabled = prefs[@"Enabled"];

    if (enabled) {
        gEnabled = [enabled boolValue];
    }

    id key = prefs[@"GoogleAPIKey"];

    if ([key isKindOfClass:NSString.class]) {

        gAPIKey = [[key
            stringByTrimmingCharactersInSet:
            NSCharacterSet.whitespaceAndNewlineCharacterSet] copy];
    }

    id language = prefs[@"TargetLanguage"];

    if ([language isKindOfClass:NSString.class] &&
        language.length > 0) {

        gTargetLanguage = [language copy];
    }

    THTMLog(@"Preferences loaded.");
}

#pragma mark - Text Validation

static BOOL THTMIsValidText(NSString *text) {

    if (![text isKindOfClass:NSString.class]) {
        return NO;
    }

    NSString *trimmed =
    [text stringByTrimmingCharactersInSet:
     NSCharacterSet.whitespaceAndNewlineCharacterSet];

    if (!trimmed.length || trimmed.length > 3000) {
        return NO;
    }

    return [trimmed
        rangeOfCharacterFromSet:
        NSCharacterSet.alphanumericCharacterSet].location != NSNotFound;
}

static NSString *THTMCacheKey(NSString *source) {

    return [NSString stringWithFormat:@"%@\n%@",
            gTargetLanguage ?: @"vi",
            source];
}

#pragma mark - Google Translation API

static void THTMTranslateText(
    NSString *source,
    void (^completion)(NSString *)
) {

    if (!completion) {
        return;
    }

    if (!gEnabled ||
        !gAPIKey.length ||
        !THTMIsValidText(source)) {

        completion(nil);
        return;
    }

    NSString *cacheKey = THTMCacheKey(source);

    NSString *cached = [gCache objectForKey:cacheKey];

    if (cached.length) {
        completion(cached);
        return;
    }

    NSURLComponents *components =
    [NSURLComponents componentsWithString:
     @"https://translation.googleapis.com/language/translate/v2"];

    components.queryItems = @[
        [NSURLQueryItem queryItemWithName:@"key"
                                    value:gAPIKey]
    ];

    NSURL *url = components.URL;

    if (!url) {
        completion(nil);
        return;
    }

    NSMutableURLRequest *request =
    [NSMutableURLRequest requestWithURL:url
                            cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                        timeoutInterval:20.0];

    request.HTTPMethod = @"POST";

    NSDictionary *body = @{
        @"q": source,
        @"target": gTargetLanguage,
        @"format": @"text"
    };

    NSError *jsonError = nil;

    request.HTTPBody =
    [NSJSONSerialization dataWithJSONObject:body
                                    options:0
                                      error:&jsonError];

    if (!request.HTTPBody || jsonError) {
        THTMLog(@"JSON serialization failed: %@", jsonError);
        completion(nil);
        return;
    }

    [request setValue:@"application/json"
   forHTTPHeaderField:@"Content-Type"];

    // FIX 1: Correct Objective-C message-send brackets.
    [[gSession dataTaskWithRequest:request
                 completionHandler:^(NSData *data,
                                     NSURLResponse *response,
                                     NSError *error) {

        if (error || !data.length) {

            THTMLog(@"Network error: %@", error);

            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil);
            });

            return;
        }

        NSHTTPURLResponse *httpResponse =
        (NSHTTPURLResponse *)response;

        if (httpResponse.statusCode != 200) {

            THTMLog(@"Google API HTTP error: %ld",
                    (long)httpResponse.statusCode);

            dispatch_async(dispatch_get_main_queue(), ^{
                completion(nil);
            });

            return;
        }

        NSDictionary *json =
        [NSJSONSerialization JSONObjectWithData:data
                                        options:0
                                          error:nil];

        NSArray *translations =
        json[@"data"][@"translations"];

        NSString *translated = nil;

        if ([translations isKindOfClass:NSArray.class] &&
            translations.count > 0) {

            id value = translations.firstObject[@"translatedText"];

            if ([value isKindOfClass:NSString.class]) {
                translated = value;
            }
        }

        dispatch_async(dispatch_get_main_queue(), ^{

            if (translated.length > 0) {

                [gCache setObject:translated
                           forKey:cacheKey];

                completion(translated);

            } else {

                completion(nil);
            }
        });

    }] resume];
}

#pragma mark - Translation State

// FIX 2: Associated-object keys must be const void *.

static BOOL THTMShouldTranslate(
    UIView *view,
    NSString *current,
    const void *translatedKey,
    const void *sourceKey
) {

    if (!view || !THTMIsValidText(current)) {
        return NO;
    }

    NSString *previousTranslated =
    objc_getAssociatedObject(view, translatedKey);

    if ([previousTranslated isEqualToString:current]) {
        return NO;
    }

    NSString *previousSource =
    objc_getAssociatedObject(view, sourceKey);

    if ([previousSource isEqualToString:current]) {
        return NO;
    }

    objc_setAssociatedObject(
        view,
        sourceKey,
        current,
        OBJC_ASSOCIATION_COPY_NONATOMIC
    );

    return YES;
}

static void THTMMarkTranslated(
    UIView *view,
    NSString *translated,
    const void *translatedKey
) {

    if (!view || !translated.length) {
        return;
    }

    objc_setAssociatedObject(
        view,
        translatedKey,
        translated,
        OBJC_ASSOCIATION_COPY_NONATOMIC
    );
}

#pragma mark - UILabel

static void THTMTranslateLabel(UILabel *label) {

    NSString *source = label.text;

    if (!THTMShouldTranslate(
        label,
        source,
        &THTMLabelTranslatedKey,
        &THTMLabelSourceKey
    )) {
        return;
    }

    __weak UILabel *weakLabel = label;

    THTMTranslateText(source, ^(NSString *translated) {

        UILabel *strongLabel = weakLabel;

        if (!strongLabel || !translated.length) {
            return;
        }

        if (![strongLabel.text isEqualToString:source]) {
            return;
        }

        strongLabel.text = translated;

        THTMMarkTranslated(
            strongLabel,
            translated,
            &THTMLabelTranslatedKey
        );
    });
}

#pragma mark - UIButton

static void THTMTranslateButton(UIButton *button) {

    UIControlState states[] = {
        UIControlStateNormal,
        UIControlStateHighlighted,
        UIControlStateSelected
    };

    for (NSInteger i = 0; i < 3; i++) {

        UIControlState state = states[i];

        NSString *source = [button titleForState:state];

        const void *sourceKey = &THTMButtonSourceKeys[i];
        const void *translatedKey = &THTMButtonTranslatedKeys[i];

        if (!THTMShouldTranslate(
            button,
            source,
            translatedKey,
            sourceKey
        )) {
            continue;
        }

        __weak UIButton *weakButton = button;

        THTMTranslateText(source, ^(NSString *translated) {

            UIButton *strongButton = weakButton;

            if (!strongButton || !translated.length) {
                return;
            }

            if (![[strongButton titleForState:state]
                  isEqualToString:source]) {
                return;
            }

            [strongButton setTitle:translated
                          forState:state];

            THTMMarkTranslated(
                strongButton,
                translated,
                translatedKey
            );
        });
    }
}

#pragma mark - UITextField

static void THTMTranslateField(UITextField *field) {

    BOOL isPlaceholder = field.text.length == 0;

    NSString *source = isPlaceholder
        ? field.placeholder
        : field.text;

    if (!THTMShouldTranslate(
        field,
        source,
        &THTMFieldTranslatedKey,
        &THTMFieldSourceKey
    )) {
        return;
    }

    __weak UITextField *weakField = field;

    THTMTranslateText(source, ^(NSString *translated) {

        UITextField *strongField = weakField;

        if (!strongField || !translated.length) {
            return;
        }

        NSString *current = isPlaceholder
            ? strongField.placeholder
            : strongField.text;

        if (![current isEqualToString:source]) {
            return;
        }

        if (isPlaceholder) {
            strongField.placeholder = translated;
        } else {
            strongField.text = translated;
        }

        THTMMarkTranslated(
            strongField,
            translated,
            &THTMFieldTranslatedKey
        );
    });
}

#pragma mark - UITextView

static void THTMTranslateTextView(UITextView *textView) {

    if (textView.isEditable) {
        return;
    }

    NSString *source = textView.text;

    if (!THTMShouldTranslate(
        textView,
        source,
        &THTMTextViewTranslatedKey,
        &THTMTextViewSourceKey
    )) {
        return;
    }

    __weak UITextView *weakTextView = textView;

    THTMTranslateText(source, ^(NSString *translated) {

        UITextView *strongTextView = weakTextView;

        if (!strongTextView || !translated.length) {
            return;
        }

        if (![strongTextView.text isEqualToString:source]) {
            return;
        }

        strongTextView.text = translated;

        THTMMarkTranslated(
            strongTextView,
            translated,
            &THTMTextViewTranslatedKey
        );
    });
}

#pragma mark - View Scanner

static void THTMScanView(UIView *view) {

    if (!view || view.tag == THTMButtonTag) {
        return;
    }

    if ([view isKindOfClass:UILabel.class]) {

        THTMTranslateLabel((UILabel *)view);

    } else if ([view isKindOfClass:UIButton.class]) {

        THTMTranslateButton((UIButton *)view);

    } else if ([view isKindOfClass:UITextField.class]) {

        THTMTranslateField((UITextField *)view);

    } else if ([view isKindOfClass:UITextView.class]) {

        THTMTranslateTextView((UITextView *)view);
    }

    for (UIView *child in [view.subviews copy]) {
        THTMScanView(child);
    }
}

#pragma mark - Floating Button Controller

@interface THTMController : NSObject

+ (void)tap:(UIButton *)sender;

+ (void)pan:(UIPanGestureRecognizer *)pan;

@end

@implementation THTMController

+ (void)tap:(UIButton *)sender {

    if (!gEnabled) {
        return;
    }

    UIWindow *window = sender.window;

    if (!window) {
        return;
    }

    if (!gAPIKey.length) {

        [sender setTitle:@"API?"
                forState:UIControlStateNormal];

        THTMLog(@"Missing Google API Key.");

        return;
    }

    [sender setTitle:@"..."
            forState:UIControlStateNormal];

    THTMScanView(window);

    dispatch_after(
        dispatch_time(DISPATCH_TIME_NOW,
                      (int64_t)(1.2 * NSEC_PER_SEC)),
        dispatch_get_main_queue(),
        ^{

            if (sender.window) {

                [sender setTitle:@"THTM"
                        forState:UIControlStateNormal];
            }
        }
    );
}

+ (void)pan:(UIPanGestureRecognizer *)pan {

    UIView *button = pan.view;

    UIView *parent = button.superview;

    if (!button || !parent) {
        return;
    }

    CGPoint delta = [pan translationInView:parent];

    button.center = CGPointMake(
        button.center.x + delta.x,
        button.center.y + delta.y
    );

    [pan setTranslation:CGPointZero inView:parent];

    if (pan.state == UIGestureRecognizerStateEnded ||
        pan.state == UIGestureRecognizerStateCancelled) {

        CGFloat width = parent.bounds.size.width;

        CGFloat x = button.center.x < width / 2
            ? 30
            : width - 30;

        CGFloat y = MIN(
            MAX(button.center.y, 60),
            parent.bounds.size.height - 60
        );

        [UIView animateWithDuration:0.2 animations:^{

            button.center = CGPointMake(x, y);

        }];
    }
}

@end

#pragma mark - Floating Button Installation

static void THTMInstallButton(UIWindow *window) {

    if (!window || window.hidden) {
        return;
    }

    if ([window viewWithTag:THTMButtonTag]) {
        return;
    }

    UIButton *button =
    [UIButton buttonWithType:UIButtonTypeCustom];

    button.tag = THTMButtonTag;

    button.frame = CGRectMake(20, 150, 52, 52);

    [button setTitle:@"THTM"
            forState:UIControlStateNormal];

    [button setTitleColor:UIColor.whiteColor
                 forState:UIControlStateNormal];

    button.titleLabel.font =
    [UIFont boldSystemFontOfSize:13];

    button.backgroundColor =
    [UIColor colorWithRed:0.12
                    green:0.50
                     blue:0.95
                    alpha:0.95];

    button.layer.cornerRadius = 26;

    button.layer.shadowColor =
    UIColor.blackColor.CGColor;

    button.layer.shadowOffset = CGSizeMake(0, 2);

    button.layer.shadowOpacity = 0.3;

    button.layer.shadowRadius = 4;

    [button addTarget:THTMController.class
               action:@selector(tap:)
     forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *pan =
    [[UIPanGestureRecognizer alloc]
     initWithTarget:THTMController.class
     action:@selector(pan:)];

    [button addGestureRecognizer:pan];

    [window addSubview:button];

    [window bringSubviewToFront:button];
}

#pragma mark - UIWindow Hook

%hook UIWindow

- (void)makeKeyAndVisible {

    %orig;

    dispatch_async(dispatch_get_main_queue(), ^{

        THTMInstallButton(self);

    });
}

%end

#pragma mark - Constructor

%ctor {

    @autoreleasepool {

        gCache = [NSCache new];

        gCache.countLimit = 1000;

        gCache.totalCostLimit = 4 * 1024 * 1024;

        NSURLSessionConfiguration *config =
        [NSURLSessionConfiguration ephemeralSessionConfiguration];

        config.timeoutIntervalForRequest = 20.0;

        gSession =
        [NSURLSession sessionWithConfiguration:config];

        THTMLoadPreferences();

        THTMLog(@"THTM initialized successfully.");
    }
}