#import <Foundation/Foundation.h>

@interface MRStore : NSObject
+ (NSArray<NSString *> *)columns:(NSURL *)url;
+ (NSData *)search:(NSURL *)url query:(NSString *)query mode:(NSString *)mode
           selected:(NSDictionary *)selected stop:(BOOL(^)(void))stop progress:(void(^)(int))progress;
+ (NSArray *)page:(NSURL *)url ids:(NSData *)ids offset:(NSUInteger)offset;
+ (void)demo:(NSURL *)file;
@end
