#import "Search.h"
#import <sqlite3.h>

static void fail(NSString *s) { @throw [NSException exceptionWithName:@"Marsad" reason:s userInfo:nil]; }
static void sqlOK(int result) { if (result != SQLITE_OK) fail(@"تعذّرت قراءة القاعدة. اختر ملف SQLite سليم وغير مشفّر."); }
static sqlite3 *openDB(NSURL *u) {
    sqlite3 *d=NULL;
    if (sqlite3_open_v2(u.fileSystemRepresentation,&d,SQLITE_OPEN_READONLY,NULL)!=SQLITE_OK) {
        sqlite3_close(d); fail(@"تعذّر فتح الملف.");
    }
    sqlite3_exec(d,"PRAGMA trusted_schema=OFF",NULL,NULL,NULL);
    sqlite3_limit(d,SQLITE_LIMIT_LENGTH,16*1024*1024);
    return d;
}
static sqlite3_stmt *prepare(sqlite3 *d,NSString *q) {
    sqlite3_stmt *s=NULL; sqlOK(sqlite3_prepare_v2(d,q.UTF8String,-1,&s,NULL)); return s;
}
static NSString *value(sqlite3_stmt *s,int i) {
    if (sqlite3_column_type(s,i)==SQLITE_BLOB) return @"[بيانات ثنائية]";
    if (sqlite3_column_type(s,i)==SQLITE_NULL) return @"";
    const unsigned char *v=sqlite3_column_text(s,i); if (!v) return @"";
    return [[NSString alloc] initWithBytes:v length:sqlite3_column_bytes(s,i) encoding:NSUTF8StringEncoding] ?: @"[نص غير مقروء]";
}
static NSArray *schema(sqlite3 *d) {
    sqlite3_stmt *s=prepare(d,@"SELECT name FROM pragma_table_info('person') WHERE EXISTS (SELECT 1 FROM sqlite_schema WHERE lower(name)='person' AND type='table')");
    NSMutableArray *a=[NSMutableArray array];
    @try { int rc; while ((rc=sqlite3_step(s))==SQLITE_ROW) [a addObject:value(s,0).lowercaseString];
        if(rc!=SQLITE_DONE) fail(@"تعذّر فحص أعمدة الملف.");
        if(!a.count) fail(@"ماكو جدول person بهذا الملف.");
    } @finally {sqlite3_finalize(s);} return a;
}
static NSArray *fields(NSArray *cols, NSArray *candidates) {
    NSMutableArray *r=[NSMutableArray array]; for(NSString *k in candidates) if([cols containsObject:k]) [r addObject:k]; return r;
}
static NSString *quoted(NSString *s) { return [NSString stringWithFormat:@"\"%@\"",[s stringByReplacingOccurrencesOfString:@"\"" withString:@"\"\""]]; }
static NSString *norm(NSString *s) {
    s=s.precomposedStringWithCompatibilityMapping.lowercaseString;
    NSMutableString *out=[NSMutableString string]; BOOL space=YES;
    for(NSUInteger i=0;i<s.length;i++){
        unichar c=[s characterAtIndex:i];
        if(c==0x640 || (c>=0x64b && c<=0x65f) || c==0x670 || (c>=0x6d6 && c<=0x6ed) || (c>=0x200b && c<=0x200f) || (c>=0x202a && c<=0x202e) || (c>=0x2066 && c<=0x2069) || c==0xfeff) continue;
        if(c==0x622||c==0x623||c==0x625||c==0x671)c=0x627;
        if(c==0x649||c==0x6cc)c=0x64a;
        if(c==0x6a9)c=0x643;
        if(c==0x629)c=0x647;
        if(c<=32||(c>=127 && c<=160)||[[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember:c]||[ @"_،,./-" rangeOfString:[NSString stringWithCharacters:&c length:1]].location!=NSNotFound){
            if(!space)[out appendString:@" "];space=YES; continue;
        }
        [out appendString:[NSString stringWithCharacters:&c length:1]];space=NO;
    }
    return [out stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
}
static NSString *merge(NSString *s) {
    if (![s containsString:@"عبد "]) return s;
    return [s stringByReplacingOccurrencesOfString:@"(?<!\\S)عبد +(?=ال\\S)" withString:@"عبد" options:NSRegularExpressionSearch range:NSMakeRange(0,s.length)];
}
static NSString *phone(NSString *s){
    NSMutableString *o=[NSMutableString string]; for(NSUInteger j=0;j<s.length;j++){
        unichar c=[s characterAtIndex:j]; if(c>=0x660&&c<=0x669)c=c-0x660+'0';if(c>=0x6f0&&c<=0x6f9)c=c-0x6f0+'0';
        if(c>='0'&&c<='9')[o appendFormat:@"%c",(int)c];}
    NSString *n=o;
    if([n hasPrefix:@"00964"])n=[n substringFromIndex:5]; else if([n hasPrefix:@"964"])n=[n substringFromIndex:3];
    return n.length==10&&[n hasPrefix:@"7"]?[@"0" stringByAppendingString:n]:n;
}
static BOOL match(NSString *n,NSArray *terms,NSString *compact) {
    NSArray *words=[n componentsSeparatedByString:@" "]; NSUInteger j=0;
    for(NSString *t in terms){
        while(j<words.count && ![words[j] hasPrefix:t])j++;
        if(j==words.count){
            for(NSUInteger i=0;i<words.count;i++){
                if(![words[i] hasPrefix:[compact substringToIndex:1]]) continue;
                if([[[words subarrayWithRange:NSMakeRange(i,words.count-i)] componentsJoinedByString:@""] hasPrefix:compact])return YES;
            } return NO;
        }j++;
    }return YES;
}
@implementation MRStore
+ (NSArray *)columns:(NSURL *)u {sqlite3 *d=openDB(u); @try{return schema(d);}@finally{sqlite3_close(d);}}
+ (NSData *)search:(NSURL *)u query:(NSString *)query mode:(NSString *)mode selected:(NSDictionary *)sel stop:(BOOL(^)(void))stop progress:(void(^)(int))progress {
    sqlite3 *d=openDB(u);sqlite3_stmt *s=NULL;
    @try {
        sqlOK(sqlite3_exec(d,"BEGIN",NULL,NULL,NULL));NSArray *cols=schema(d);
        BOOL family=[mode isEqual:@"family"], number=[mode isEqual:@"phone"];
        NSArray *keys;
        if(family){keys=fields(cols,@[@"fam_no",@"rc_no"]);if(keys.count!=2||![sel[@"fam_no"] length]||![sel[@"rc_no"] length])fail(@"لا توجد معرّفات أسرة ومركز كافية.");}
        else if(number){ NSMutableArray *p=[NSMutableArray array];NSArray *aliases=@[@"phone",@"phone_number",@"phone_no",@"mobile",@"mobile_number",@"mobile_no",@"telephone",@"tel",@"msisdn",@"رقم الهاتف",@"رقم_الهاتف",@"الهاتف",@"هاتف"];
            for(NSString *col in cols){NSString *base=[col stringByReplacingOccurrencesOfString:@"[ _-]*[0-9٠-٩]+$" withString:@"" options:NSRegularExpressionSearch range:NSMakeRange(0,col.length)];if([aliases containsObject:base])[p addObject:col];} keys=p;if(!keys.count)fail(@"لا يوجد حقل هاتف معروف في هذه القاعدة.");}
        else {keys=fields(cols,@[@"p_first",@"p_father",@"p_grand"]);if(!keys.count){keys=fields(cols,@[@"full_name",@"name"]);if(keys.count)keys=@[keys[0]];}if(!keys.count)fail(@"لا توجد أعمدة اسم مدعومة.");}
        NSString *q=number?phone(query):merge(norm(query)); if(!family&&!q.length)fail(@"أدخل قيمة للبحث.");
        NSArray *terms=[q componentsSeparatedByString:@" "];NSString *compact=[terms componentsJoinedByString:@""];
        NSMutableArray *parts=[NSMutableArray array];for(NSString *k in keys)[parts addObject:quoted(k)];
        s=prepare(d,@"SELECT count(*) FROM person"); if(sqlite3_step(s)!=SQLITE_ROW)fail(@"تعذّر عدّ السجلات.");
        long long total=sqlite3_column_int64(s,0);sqlite3_finalize(s);s=NULL;
        s=prepare(d,[NSString stringWithFormat:@"SELECT rowid,%@ FROM person ORDER BY rowid",[parts componentsJoinedByString:@","]]);
        NSMutableData *ids=[NSMutableData data];NSMutableDictionary *cache=[NSMutableDictionary dictionary];long long done=0;int prev=-1,rc;
        while((rc=sqlite3_step(s))==SQLITE_ROW){@autoreleasepool{
            if((done%256)==0 && stop())fail(@"أُلغي البحث.");
            BOOL yes=NO;
            if(family)yes=[value(s,1) isEqual:sel[@"fam_no"]] && [value(s,2) isEqual:sel[@"rc_no"]];
            else if(number){for(int i=0;i<(int)keys.count;i++)if([phone(value(s,i+1)) isEqual:q]){yes=YES;break;}}
            else {NSMutableArray *tokens=[NSMutableArray array];for(int i=0;i<(int)keys.count;i++){NSString *v=value(s,i+1),*t=cache[v];if(!t){if(cache.count>=32000)[cache removeAllObjects];t=norm(v);cache[v]=t;}if(t.length)[tokens addObject:t];}
                yes=match(merge([tokens componentsJoinedByString:@" "]),terms,compact);}
            if(yes){sqlite3_int64 k=sqlite3_column_int64(s,0);[ids appendBytes:&k length:sizeof k];}
            int p=(int)MIN(99,100*(++done)/MAX(total,1));if(p!=prev){progress(p);prev=p;}
        }}
        if(rc!=SQLITE_DONE)fail(@"تعذّر إكمال قراءة السجلات."); if(stop())fail(@"أُلغي البحث.");return ids;
    } @finally {sqlite3_finalize(s);sqlite3_close(d);}
}
+ (NSArray *)page:(NSURL *)u ids:(NSData *)ids offset:(NSUInteger)offset {
    NSUInteger count=ids.length/sizeof(sqlite3_int64);if(offset>=count)return @[];
    sqlite3 *d=openDB(u);sqlite3_stmt *s=NULL;NSMutableArray *rows=[NSMutableArray array];
    @try {s=prepare(d,@"SELECT * FROM person WHERE rowid=?");const sqlite3_int64 *a=ids.bytes;
        for(NSUInteger i=offset;i<MIN(count,offset+50);i++){@autoreleasepool{
            sqlOK(sqlite3_bind_int64(s,1,a[i])); int rc=sqlite3_step(s);
            if(rc==SQLITE_ROW){NSMutableDictionary *r=[NSMutableDictionary dictionary];for(int j=0;j<sqlite3_column_count(s);j++){NSString *k=@(sqlite3_column_name(s,j)).lowercaseString;r[k]=value(s,j);}[rows addObject:r];}
            else if(rc!=SQLITE_DONE)fail(@"تعذّر عرض الصفحة.");sqlite3_reset(s);
        }}return rows;
    } @finally {sqlite3_finalize(s);sqlite3_close(d);}
}
+ (void)demo:(NSURL *)file {
    sqlite3 *d=NULL;int rc=sqlite3_open(file.fileSystemRepresentation,&d);
    @try {sqlOK(rc);sqlOK(sqlite3_exec(d,"BEGIN; CREATE TABLE person(p_first TEXT,p_father TEXT,p_grand TEXT,p_birth TEXT,rc_no TEXT,fam_no TEXT,seq_no TEXT); INSERT INTO person VALUES ('نور','عبد الله','تجريبي','200300','D','DEMO-A','01'),('سارة','عبدالله','تجريبي','200500','D','DEMO-A','02'),('حسن','علي','مثال','200100','D','DEMO-B','01'); COMMIT;",NULL,NULL,NULL));} @finally{sqlite3_close(d);}
}
@end
