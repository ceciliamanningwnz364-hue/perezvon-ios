#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <AVFoundation/AVFoundation.h>
#import "neva.h"

// Called on a Go worker thread. The speech callbacks and UIKit use separate queues.
int synth(const char* variant,const char* phrase,const char* dest) {
 @autoreleasepool {
  NSString *key=@(variant),*text=@(phrase),*path=@(dest);
  dispatch_semaphore_t done=dispatch_semaphore_create(0);
  __block AVSpeechSynthesizer *speaker=nil;
  __block int ok=1;
  dispatch_async(dispatch_get_main_queue(),^{
   speaker=[AVSpeechSynthesizer new];
   AVSpeechUtterance *line=[[AVSpeechUtterance alloc] initWithString:text];
   line.voice=[AVSpeechSynthesisVoice voiceWithLanguage:@"ru-RU"];
   if(!line.voice){dispatch_semaphore_signal(done);return;}
   line.pitchMultiplier=[key isEqual:@"natasha"]?1.06:[key isEqual:@"denis"]?.96:.91;
   line.rate=[key isEqual:@"denis"]?.49:.47;
   NSMutableData *data=[NSMutableData data];
   [speaker writeUtterance:line toBufferCallback:^(AVAudioBuffer* buffer){
    AVAudioPCMBuffer *pcm=(AVAudioPCMBuffer *)buffer;
    if(![pcm isKindOfClass:AVAudioPCMBuffer.class]||pcm.frameLength==0){
      if(data.length>6000&&[data writeToFile:path options:NSDataWritingAtomic error:nil])ok=0;
      dispatch_semaphore_signal(done);return;
    }
    const float *f=pcm.floatChannelData?pcm.floatChannelData[0]:NULL;
    const int16_t *i=pcm.int16ChannelData?pcm.int16ChannelData[0]:NULL;
    if(!f&&!i)return;
    for(double j=0;j<pcm.frameLength;j+=pcm.format.sampleRate/22050.0){
      NSUInteger k=(NSUInteger)j*pcm.stride;
      int16_t val=f?(int16_t)(MAX(-1.f,MIN(1.f,f[k]))*32000):i[k];
      [data appendBytes:&val length:2];
    }
   }];
  });
  BOOL expired=dispatch_semaphore_wait(done,dispatch_time(DISPATCH_TIME_NOW,50*NSEC_PER_SEC))!=0;
  dispatch_async(dispatch_get_main_queue(),^{if(expired)[speaker stopSpeakingAtBoundary:AVSpeechBoundaryImmediate];speaker=nil;});
  return expired?1:ok;
 }
}

@interface NevaApp : UIResponder<UIApplicationDelegate,WKScriptMessageHandler,WKUIDelegate,WKNavigationDelegate>
@property(strong,nonatomic) UIWindow* window;
@property(strong,nonatomic) WKWebView* web;
@property(strong,nonatomic) NSURL* localURL;
@property(strong,nonatomic) UILabel* status;
@property(strong,nonatomic) UIView* cover;
@end
@implementation NevaApp
-(BOOL)application:(UIApplication*)app didFinishLaunchingWithOptions:(NSDictionary*)options{
 self.window=[[UIWindow alloc]initWithFrame:UIScreen.mainScreen.bounds];
 UIViewController *vc=[UIViewController new];self.window.rootViewController=vc;
 self.window.overrideUserInterfaceStyle=UIUserInterfaceStyleLight;
 vc.view.backgroundColor=[UIColor colorWithWhite:.96 alpha:1];
 WKWebViewConfiguration *config=[WKWebViewConfiguration new];
 config.websiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
 config.allowsInlineMediaPlayback=YES;config.mediaTypesRequiringUserActionForPlayback=WKAudiovisualMediaTypeNone;
 [config.userContentController addScriptMessageHandler:self name:@"exportFile"];
 self.web=[[WKWebView alloc]initWithFrame:CGRectZero configuration:config];
 self.web.translatesAutoresizingMaskIntoConstraints=NO;self.web.UIDelegate=self;self.web.navigationDelegate=self;
 self.web.scrollView.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
 [vc.view addSubview:self.web];
 UILayoutGuide *safe=vc.view.safeAreaLayoutGuide;
 [NSLayoutConstraint activateConstraints:@[[self.web.topAnchor constraintEqualToAnchor:safe.topAnchor],[self.web.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],[self.web.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],[self.web.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor]]];
 self.status=[[UILabel alloc]initWithFrame:vc.view.bounds];self.status.textAlignment=NSTextAlignmentCenter;self.status.numberOfLines=0;self.status.font=[UIFont boldSystemFontOfSize:20];self.status.text=@"НЕВА\nЗагрузка…";
 [vc.view addSubview:self.status];[self.window makeKeyAndVisible];
 app.idleTimerDisabled=YES;
 dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
  @autoreleasepool{
   NSFileManager* fm=NSFileManager.defaultManager;
   NSURL* home=[fm URLForDirectory:NSApplicationSupportDirectory inDomain:NSUserDomainMask appropriateForURL:nil create:YES error:nil];
   [home setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil];
   char *link=home?NevaStart((char*)NSBundle.mainBundle.resourcePath.fileSystemRepresentation,(char*)home.path.fileSystemRepresentation):NULL;
   NSURL *url=link&&link[0]?[NSURL URLWithString:@(link)]:nil;
   free(link);
   dispatch_async(dispatch_get_main_queue(),^{
    self.localURL=url;
    if(!url){self.status.text=@"Не удалось открыть хранилище НЕВЫ.\nПроверьте свободное место.";return;}
    [self.web loadRequest:[NSURLRequest requestWithURL:url]];
   });
  }
 });
 return YES;
}
-(void)webView:(WKWebView*)w didFinishNavigation:(WKNavigation*)n{[self.status removeFromSuperview];}
-(void)webView:(WKWebView*)w didFailProvisionalNavigation:(WKNavigation*)n withError:(NSError*)error{self.status.text=@"Не удалось открыть интерфейс.\nПерезапустите приложение.";}
-(void)webViewWebContentProcessDidTerminate:(WKWebView*)w{if(self.localURL)[w loadRequest:[NSURLRequest requestWithURL:self.localURL]];}
-(void)webView:(WKWebView*)w decidePolicyForNavigationAction:(WKNavigationAction*)act decisionHandler:(void(^)(WKNavigationActionPolicy))handler{
 NSURL* u=act.request.URL;
 BOOL yes=[u.scheme isEqual:@"http"]&&[u.host isEqual:@"127.0.0.1"]&&[u.port isEqual:self.localURL.port];
 handler(yes?WKNavigationActionPolicyAllow:WKNavigationActionPolicyCancel);
}
-(void)webView:(WKWebView*)w runJavaScriptConfirmPanelWithMessage:(NSString*)msg initiatedByFrame:(WKFrameInfo*)frame completionHandler:(void(^)(BOOL))finish{
 UIAlertController* a=[UIAlertController alertControllerWithTitle:@"НЕВА" message:msg preferredStyle:UIAlertControllerStyleAlert];
 [a addAction:[UIAlertAction actionWithTitle:@"Отмена" style:UIAlertActionStyleCancel handler:^(UIAlertAction *x){finish(NO);}]];
 [a addAction:[UIAlertAction actionWithTitle:@"Продолжить" style:UIAlertActionStyleDefault handler:^(UIAlertAction *x){finish(YES);}]];
 [self.window.rootViewController presentViewController:a animated:YES completion:nil];
}
-(void)userContentController:(WKUserContentController*)u didReceiveScriptMessage:(WKScriptMessage*)message{
 if(!message.frameInfo.isMainFrame||![message.frameInfo.securityOrigin.host isEqual:@"127.0.0.1"]||message.frameInfo.securityOrigin.port!=self.localURL.port.integerValue)return;
 if(![message.body isKindOfClass:NSDictionary.class])return;
 NSString *b64=message.body[@"data"];NSString *name=message.body[@"name"];
 if(![b64 isKindOfClass:NSString.class]||![name isKindOfClass:NSString.class]||![name.pathExtension isEqual:@"xlsx"]||b64.length>32000000)return;
 NSData *data=[[NSData alloc]initWithBase64EncodedString:b64 options:0];
 NSURL *dir=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString] isDirectory:YES];
 [NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
 NSURL *file=[dir URLByAppendingPathComponent:name.lastPathComponent];
 if(![data writeToURL:file options:NSDataWritingAtomic error:nil])return;
 UIActivityViewController *share=[[UIActivityViewController alloc]initWithActivityItems:@[file] applicationActivities:nil];
 share.popoverPresentationController.sourceView=self.web;share.popoverPresentationController.sourceRect=CGRectMake(32,32,1,1);
 share.completionWithItemsHandler=^(UIActivityType type,BOOL sent,NSArray *items,NSError *error){[NSFileManager.defaultManager removeItemAtURL:dir error:nil];};
 [self.window.rootViewController presentViewController:share animated:YES completion:nil];
}
-(void)applicationDidEnterBackground:(UIApplication*)app{
 self.cover=[[UIView alloc]initWithFrame:self.window.bounds];self.cover.backgroundColor=UIColor.systemBackgroundColor;
 [self.window addSubview:self.cover];
}
-(void)applicationDidBecomeActive:(UIApplication*)app{[self.cover removeFromSuperview];self.cover=nil;}
@end
int main(int argc,char **argv){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(NevaApp.class));}}
