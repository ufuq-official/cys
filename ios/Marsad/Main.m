#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import "Search.h"

@interface Station : UIViewController <WKScriptMessageHandler,WKNavigationDelegate,UIDocumentPickerDelegate>
@property (nonatomic,strong) WKWebView *web;
@property (nonatomic,strong) NSURL *root;
@property (nonatomic,strong) NSURL *active;
@property (nonatomic,strong) NSData *ids;
@property (nonatomic,strong) NSArray *rows;
@property NSInteger offset;
@property (atomic) NSUInteger generation;
@property BOOL busy;
@property (nonatomic,strong) dispatch_queue_t work;
@end
@implementation Station
- (void)viewDidLoad {
    [super viewDidLoad]; self.view.backgroundColor=[UIColor colorWithRed:.035 green:.075 blue:.12 alpha:1];
    self.work=dispatch_queue_create("org.marsad.local.search",DISPATCH_QUEUE_SERIAL);
    NSFileManager *fm=NSFileManager.defaultManager;
    self.root=[[[fm URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask] firstObject] URLByAppendingPathComponent:@"Marsad" isDirectory:YES];
    NSError *e=nil; [fm createDirectoryAtURL:self.root withIntermediateDirectories:YES attributes:@{NSFileProtectionKey:NSFileProtectionComplete} error:&e];
    [self.root setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
    NSURL *demo=[self.root URLByAppendingPathComponent:@"مثال تدريبي.db"];
    if(![fm fileExistsAtPath:demo.path]){@try{[MRStore demo:demo];}@catch(NSException *ex){[fm removeItemAtURL:demo error:nil];}}
    WKWebViewConfiguration *c=[WKWebViewConfiguration new];c.websiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
    [c.userContentController addScriptMessageHandler:self name:@"marsad"];
    self.web=[[WKWebView alloc]initWithFrame:CGRectZero configuration:c];self.web.navigationDelegate=self;
    self.web.translatesAutoresizingMaskIntoConstraints=NO;self.web.opaque=NO;self.web.backgroundColor=self.view.backgroundColor;
    [self.view addSubview:self.web];UILayoutGuide *g=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[[self.web.leadingAnchor constraintEqualToAnchor:g.leadingAnchor],[self.web.trailingAnchor constraintEqualToAnchor:g.trailingAnchor],[self.web.topAnchor constraintEqualToAnchor:g.topAnchor],[self.web.bottomAnchor constraintEqualToAnchor:g.bottomAnchor]]];
    NSURL *url=[NSBundle.mainBundle URLForResource:@"station" withExtension:@"html"];
    [self.web loadFileURL:url allowingReadAccessToURL:url];
}
- (void)webView:(WKWebView *)w decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void(^)(WKNavigationActionPolicy))handler {
    NSURL *page=[NSBundle.mainBundle URLForResource:@"station" withExtension:@"html"];
    handler([action.request.URL isEqual:page]?WKNavigationActionPolicyAllow:WKNavigationActionPolicyCancel);
}
- (UIStatusBarStyle)preferredStatusBarStyle{return UIStatusBarStyleLightContent;}
- (void)emit:(NSString *)type data:(id)data {
    NSData *json=[NSJSONSerialization dataWithJSONObject:@[type,data?:NSNull.null] options:0 error:nil];
    if(!json)return;
    NSString *arg=[[NSString alloc]initWithData:json encoding:NSUTF8StringEncoding];
    [self.web evaluateJavaScript:[NSString stringWithFormat:@"window.receive(...%@)",arg] completionHandler:nil];
}
- (NSArray<NSString *> *)files {
    NSArray *all=[NSFileManager.defaultManager contentsOfDirectoryAtPath:self.root.path error:nil]?:@[];
    NSPredicate *p=[NSPredicate predicateWithBlock:^BOOL(NSString *name,NSDictionary *bindings){return [@[@"sqlite",@"db",@"db3",@"sqlite3"] containsObject:name.pathExtension.lowercaseString];}];
    return [[all filteredArrayUsingPredicate:p] sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
}
- (void)picker {
    UIDocumentPickerViewController *pick=[[UIDocumentPickerViewController alloc]initForOpeningContentTypes:@[UTTypeData] asCopy:YES];
    pick.delegate=self;pick.allowsMultipleSelection=NO;[self presentViewController:pick animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *u=urls.firstObject; if(!u)return;
    if(![@[@"sqlite",@"db",@"db3",@"sqlite3"] containsObject:u.pathExtension.lowercaseString]){[self emit:@"error" data:@"اختر ملف SQLite بعد فك الضغط."];return;}
    self.busy=YES;[self emit:@"importing" data:@YES];dispatch_async(self.work,^{
        NSString *message=nil; NSURL *dest=[self.root URLByAppendingPathComponent:u.lastPathComponent];BOOL copied=NO;
        @try{
            [MRStore columns:u];NSError *error=nil;
            if(![NSFileManager.defaultManager copyItemAtURL:u toURL:dest error:&error])
                @throw [NSException exceptionWithName:@"copy" reason:error.code==NSFileWriteFileExistsError?@"هذا الملف مستورد من قبل.":@"تعذّر النسخ. تحقّق من مساحة الجهاز." userInfo:nil];
            copied=YES;
            if(![NSFileManager.defaultManager setAttributes:@{NSFileProtectionKey:NSFileProtectionComplete} ofItemAtPath:dest.path error:&error] || ![dest setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:&error])
                @throw [NSException exceptionWithName:@"protect" reason:@"لم يكتمل حفظ الملف." userInfo:nil];
        }@catch(NSException *e){message=e.reason;if(copied)[NSFileManager.defaultManager removeItemAtURL:dest error:nil];}
        dispatch_async(dispatch_get_main_queue(),^{self.busy=NO;if(message){[self emit:@"error" data:message];return;}self.active=nil;self.ids=nil;self.rows=nil;[self emit:@"files" data:@{@"list":self.files,@"selected":dest.lastPathComponent}];});
    });
}
- (void)userContentController:(WKUserContentController *)c didReceiveScriptMessage:(WKScriptMessage *)m {
    if(!m.frameInfo.mainFrame||![m.body isKindOfClass:NSDictionary.class])return;
    NSDictionary *b=m.body;NSString *cmd=b[@"cmd"];
    if([cmd isEqual:@"cancel"]){if(self.busy){self.generation++;self.busy=NO;[self emit:@"cancelled" data:@YES];}return;}
    if(self.busy)return;
    if([cmd isEqual:@"ready"]){[self emit:@"files" data:@{@"list":self.files}];return;}
    if([cmd isEqual:@"import"]){[self picker];return;}
    NSString *f=b[@"file"]; if(![self.files containsObject:f?:@""])return;
    NSURL *u=[self.root URLByAppendingPathComponent:f];
    if([cmd isEqual:@"change"]){self.ids=nil;self.rows=nil;self.active=nil;return;}
    BOOL paging=[cmd isEqual:@"page"];
    if(!paging&&![cmd isEqual:@"search"])return;
    if(paging && (![u isEqual:self.active]||!self.ids))return;
    NSString *mode=b[@"mode"]?:@"name",*query=b[@"q"]?:@"";
    NSDictionary *selected=@{};
    if([mode isEqual:@"family"]){NSInteger i=[b[@"index"] integerValue];if(![u isEqual:self.active]||i<0||i>=self.rows.count)return;selected=self.rows[i];}
    NSInteger offset=paging?MAX(0,[b[@"offset"] integerValue]):0;
    if(paging && offset>=self.ids.length/8)return;
    NSData *previous=self.ids;self.busy=YES;NSUInteger token=++self.generation;
    [self emit:@"start" data:@YES];
    dispatch_async(self.work,^{
        @try{
            NSData *ids=paging?previous:[MRStore search:u query:query mode:mode selected:selected stop:^BOOL{return self.generation!=token;} progress:^(int p){
                dispatch_async(dispatch_get_main_queue(),^{if(self.generation==token)[self emit:@"progress" data:@(p)];});
            }];
            NSArray *rows=[MRStore page:u ids:ids offset:offset];
            dispatch_async(dispatch_get_main_queue(),^{
                if(self.generation!=token)return;
                self.busy=NO;self.active=u;self.ids=ids;self.rows=rows;self.offset=offset;
                [self emit:@"result" data:@{@"total":@(ids.length/8),@"offset":@(offset),@"rows":rows}];
            });
        }@catch(NSException *e){NSString *reason=e.reason?:@"تعذّر إكمال البحث.";dispatch_async(dispatch_get_main_queue(),^{if(self.generation==token){self.busy=NO;self.ids=nil;self.rows=nil;self.active=nil;[self emit:@"error" data:reason];}});}
    });
}
@end
@interface Delegate : UIResponder <UIApplicationDelegate>
@property (nonatomic,strong) UIWindow *window;
@end
@implementation Delegate
- (BOOL)application:(UIApplication *)a didFinishLaunchingWithOptions:(NSDictionary *)opts {
    self.window=[[UIWindow alloc]initWithFrame:UIScreen.mainScreen.bounds];self.window.rootViewController=[Station new];[self.window makeKeyAndVisible];return YES;
}
@end
int main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(Delegate.class));}}
