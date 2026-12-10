#import "../Marsad/Search.h"
int main(){@autoreleasepool{
    NSURL *u=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    [MRStore demo:u];
    for(NSString *q in @[@"عبدالله",@"عبد الله",@"عَبْد اللّٰه"]){NSData *ids=[MRStore search:u query:q mode:@"name" selected:@{} stop:^BOOL{return NO;} progress:^(int p){}];
        if(ids.length!=16)return 1;NSArray *rows=[MRStore page:u ids:ids offset:0];if(rows.count!=2)return 2;
        NSData *fam=[MRStore search:u query:@"" mode:@"family" selected:rows[0] stop:^BOOL{return NO;} progress:^(int p){}];if(fam.length!=16)return 3;}
    [NSFileManager.defaultManager removeItemAtURL:u error:nil]; puts("Arabic name, compound spelling, record and family tests passed.");return 0;
}}
