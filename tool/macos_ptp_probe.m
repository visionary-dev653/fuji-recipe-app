// macOS ImageCaptureCore PTP 探针。默认只读；--test-fields 仅在已有本次测试授权时使用。
// 测试只改当前槽的颗粒/光滑皮肤，先落盘备份，每项测试后还原，最后逐字节核对全部字段。
#import <Foundation/Foundation.h>
#import <ImageCaptureCore/ImageCaptureCore.h>
static NSString *hex(NSData *d) {
    const unsigned char *p=d.bytes; NSMutableString *s=[NSMutableString string];
    for(NSUInteger i=0;i<d.length;i++) [s appendFormat:@"%02x",p[i]]; return s;
}
@interface Probe : NSObject <ICDeviceBrowserDelegate, ICCameraDeviceDelegate>
@property ICCameraDevice *camera;
@property NSMutableArray *records;
@property NSArray *commands;
@property NSUInteger index;
@property NSString *output;
@property BOOL finished;
@property BOOL calibrate;
@property BOOL rpc;
@property BOOL tested;
@property NSMutableDictionary *original;
@property NSString *originalSlot;
@end
@implementation Probe
- (void)finish:(NSString*)error {
    if(self.finished)return;self.finished=YES;
    NSDictionary *doc=@{@"error":error?:@"",@"camera":self.camera.name?:@"",@"records":self.records?:@[]};
    NSData *json=[NSJSONSerialization dataWithJSONObject:doc options:NSJSONWritingPrettyPrinted error:nil];
    [json writeToFile:self.output atomically:YES];
    if(!self.rpc){fprintf(stdout,"%s\n",[[NSString alloc]initWithData:json encoding:NSUTF8StringEncoding].UTF8String);fflush(stdout);}
    [self.camera requestCloseSessionWithOptions:nil completion:^(NSError *e){exit(error?1:0);}];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,NSEC_PER_SEC),dispatch_get_main_queue(),^{exit(error?1:0);});
}
- (void)next {
    if(self.index>=self.commands.count){
        if(self.rpc)return;
        if(self.calibrate && !self.tested){
            self.original=[NSMutableDictionary dictionary];
            for(NSDictionary *r in self.records) if([r[@"operation"] intValue]==0x1015){
                if(![r[@"response"] hasPrefix:@"0c00000003000120"] || [r[@"data"] length]==0){[self finish:@"backup read failed"];return;}
                if([r[@"property"] intValue]==0xD18C)self.originalSlot=r[@"data"];
                else self.original[r[@"property"]]=r[@"data"];
            }
            if(self.original.count!=25 || !self.originalSlot){[self finish:@"incomplete backup"];return;}
            NSData *backup=[NSJSONSerialization dataWithJSONObject:@{@"camera":self.camera.name?:@"",@"records":self.records} options:NSJSONWritingPrettyPrinted error:nil];
            NSString *path=[self.output stringByAppendingString:@".backup.json"];
            if(![backup writeToFile:path atomically:YES]){[self finish:@"backup persistence failed"];return;}
            NSFileHandle *file=[NSFileHandle fileHandleForWritingAtPath:path];[file synchronizeFile];[file closeFile];
            if(![[NSData dataWithContentsOfFile:path] isEqualToData:backup]){[self finish:@"backup persistence verification failed"];return;}
            self.tested=YES;NSMutableArray *tests=[NSMutableArray array];
            for(NSArray *step in @[@[@0xD195,@"0200"],@[@0xD195,@"0300"],@[@0xD195,@"0400"],@[@0xD195,@"0500"],@[@0xD198,@"0200"],@[@0xD198,@"0300"]]){
                NSNumber *prop=step[0];
                [tests addObjectsFromArray:@[@[@0x1015,@0xD18C],@[@0x1016,prop,step[1]],@[@0x1015,prop]]];
                if(prop.intValue==0xD195){
                    // 已知写入 1=关，回读 6/7；恢复尺寸时先选择相应尺寸的弱颗粒。
                    [tests addObjectsFromArray:@[@[@0x1016,prop,@"0100"],@[@0x1015,prop]]];
                    NSString *raw=self.original[prop];
                    if([raw isEqual:@"0600"] || [raw isEqual:@"0700"]){
                        [tests addObject:@[@0x1016,prop,[raw isEqual:@"0600"]?@"0200":@"0400"]];
                        [tests addObject:@[@0x1016,prop,@"0100"]];
                    }else [tests addObject:@[@0x1016,prop,raw]];
                }else [tests addObject:@[@0x1016,prop,self.original[prop]]];
                [tests addObject:@[@0x1015,prop]];
            }
            for(int prop=0xD18D;prop<=0xD1A5;prop++)[tests addObject:@[@0x1015,@(prop)]];
            [tests addObject:@[@0x1015,@0xD18C]];self.commands=tests;self.index=0;
        }else{
            if(self.tested){NSMutableDictionary *final=[NSMutableDictionary dictionary];
                for(NSDictionary *r in self.records)if([r[@"operation"] intValue]==0x1015)final[r[@"property"]]=r[@"data"];
                for(NSNumber *prop in self.original)if(![self.original[prop] isEqual:final[prop]]){[self finish:@"final backup mismatch; backup retained"];return;}
                if(![self.originalSlot isEqual:final[@0xD18C]]){[self finish:@"slot selector changed"];return;}
            }
            [self finish:nil];return;
        }
    }
    NSArray *c=self.commands[self.index++];uint16_t op=[c[0] unsignedShortValue];uint32_t prop=[c[1] unsignedIntValue];
    uint32_t words[4]={CFSwapInt32HostToLittle(prop?16:12),CFSwapInt32HostToLittle((uint32_t)op<<16|1),CFSwapInt32HostToLittle((uint32_t)self.index),CFSwapInt32HostToLittle(prop)};
    NSData *cmd=[NSData dataWithBytes:words length:prop?16:12];
    NSMutableData *out=nil;
    if(op==0x1016){
        if(!(self.tested || self.rpc) || !(prop==0xD195 || prop==0xD198 || (self.rpc && prop==0xD18C))){[self finish:@"write outside allowed fields"];return;}
        out=[NSMutableData data];NSString *h=c[2];for(NSUInteger i=0;i<h.length;i+=2){unsigned int v=0;[[NSScanner scannerWithString:[h substringWithRange:NSMakeRange(i,2)]] scanHexInt:&v];unsigned char b=v;[out appendBytes:&b length:1];}
    }
    [self.camera requestSendPTPCommand:cmd outData:out completion:^(NSData *data,NSData *response,NSError *error){
        dispatch_async(dispatch_get_main_queue(),^{
            [self.records addObject:@{@"operation":@(op),@"property":@(prop),@"data":hex(data),@"response":hex(response),@"outData":hex(out),@"error":error.description?:@""}];
            fprintf(stderr,"op=%04x prop=%04x data=%lu response=%s error=%s\n",op,prop,(unsigned long)data.length,hex(response).UTF8String,(error.description?:@"").UTF8String);
            if(self.rpc){
                NSData *line=[NSJSONSerialization dataWithJSONObject:self.records.lastObject options:0 error:nil];
                fprintf(stdout,"%s\n",[[NSString alloc]initWithData:line encoding:NSUTF8StringEncoding].UTF8String);fflush(stdout);return;
            }
            if(error){[self finish:error.description];return;}
            if(self.tested && op==0x1015 && prop==0xD18C && ![self.originalSlot isEqual:hex(data)]){[self finish:@"slot changed during test"];return;}
            [self next];
        });
    }];
}
- (void)startRPC {
    fprintf(stdout,"{\"ready\":true}\n");fflush(stdout);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
        char *line=NULL;size_t length=0;
        while(getline(&line,&length,stdin)>0){
            NSString *text=@(line);NSData *data=[text dataUsingEncoding:NSUTF8StringEncoding];
            NSDictionary *message=[NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            dispatch_async(dispatch_get_main_queue(),^{
                if([message[@"quit"] boolValue]){[self finish:nil];return;}
                int op=[message[@"operation"] intValue],prop=[message[@"property"] intValue];
                NSString *out=message[@"outData"]?:@"";
                BOOL valid=(op==0x1001 && prop==0) || (op==0x1015 && prop>=0xD18C && prop<=0xD1A5);
                if(op==0x1016 && out.length==4){
                    NSSet *grain=[NSSet setWithArray:@[@"0100",@"0200",@"0300",@"0400",@"0500",@"0600",@"0700"]];
                    valid=(prop==0xD195 && [grain containsObject:out]) ||
                        (prop==0xD198 && [@[@"0100",@"0200",@"0300"] containsObject:out]) ||
                        (prop==0xD18C && [grain containsObject:out]);
                }
                if(!valid){[self finish:@"RPC outside allowed operations"];return;}
                self.commands=op==0x1016?@[@[@(op),@(prop),out]]:@[@[@(op),@(prop)]];
                self.index=0;[self next];
            });
        }
        free(line);
    });
}
- (void)deviceBrowser:(ICDeviceBrowser*)b didAddDevice:(ICDevice*)d moreComing:(BOOL)m {
    if(self.camera || ![d isKindOfClass:ICCameraDevice.class])return;
    ICCameraDevice *c=(ICCameraDevice*)d;if(c.usbVendorID!=0x04cb)return;
    self.camera=c;c.delegate=self;fprintf(stderr,"Found %s VID=%04lx PID=%04lx\n",c.name.UTF8String,(long)c.usbVendorID,(long)c.usbProductID);
    [c requestOpenSessionWithOptions:nil completion:^(NSError *e){dispatch_async(dispatch_get_main_queue(),^{if(e){[self finish:e.description];return;}if(self.rpc)[self startRPC];else [self next];});}];
}
- (void)deviceBrowser:(ICDeviceBrowser*)b didRemoveDevice:(ICDevice*)d moreGoing:(BOOL)m {}
- (void)device:(ICDevice*)d didOpenSessionWithError:(NSError*)e {}
- (void)device:(ICDevice*)d didCloseSessionWithError:(NSError*)e {}
- (void)didRemoveDevice:(ICDevice*)d {[self finish:@"device removed"];}
- (void)deviceDidBecomeReady:(ICDevice*)d {}
- (void)device:(ICDevice*)d didEncounterError:(NSError*)e {}
- (void)cameraDevice:(ICCameraDevice*)c didAddItems:(NSArray*)a {}
- (void)cameraDevice:(ICCameraDevice*)c didRemoveItems:(NSArray*)a {}
- (void)cameraDevice:(ICCameraDevice*)c didReceiveThumbnail:(CGImageRef)t forItem:(ICCameraItem*)i error:(NSError*)e {}
- (void)cameraDevice:(ICCameraDevice*)c didReceiveMetadata:(NSDictionary*)m forItem:(ICCameraItem*)i error:(NSError*)e {}
- (void)cameraDevice:(ICCameraDevice*)c didRenameItems:(NSArray*)a {}
- (void)cameraDeviceDidChangeCapability:(ICCameraDevice*)c {}
- (void)cameraDeviceDidRemoveAccessRestriction:(ICDevice*)d {}
- (void)cameraDeviceDidEnableAccessRestriction:(ICDevice*)d {}
- (void)cameraDevice:(ICCameraDevice*)c didReceivePTPEvent:(NSData*)d {}
- (void)deviceDidBecomeReadyWithCompleteContentCatalog:(ICCameraDevice*)d {}
- (BOOL)cameraDevice:(ICCameraDevice*)c shouldGetThumbnailOfItem:(ICCameraItem*)i {return NO;}
- (BOOL)cameraDevice:(ICCameraDevice*)c shouldGetMetadataOfItem:(ICCameraItem*)i {return NO;}
@end
int main(int argc,const char **argv){@autoreleasepool{
    if(argc<2 || argc>3)return 2;Probe *p=[Probe new];p.calibrate=argc==3 && [@(argv[2]) isEqualToString:@"--test-fields"];p.rpc=argc==3 && [@(argv[2]) isEqualToString:@"--rpc"];p.output=@(argv[1]);p.records=[NSMutableArray array];
    p.commands=@[@[@0x1001,@0],@[@0x1015,@0xD18C],@[@0x1014,@0xD190],@[@0x1015,@0xD190],@[@0x1014,@0xD195],@[@0x1015,@0xD195],@[@0x1014,@0xD198],@[@0x1015,@0xD198],@[@0x1014,@0xD023],@[@0x1015,@0xD023],@[@0x1014,@0xD007],@[@0x1015,@0xD007],@[@0x1014,@0xD02E],@[@0x1015,@0xD02E]];
    if(p.calibrate){NSMutableArray *reads=[NSMutableArray arrayWithArray:@[@[@0x1001,@0],@[@0x1015,@0xD18C]]];for(int prop=0xD18D;prop<=0xD1A5;prop++)[reads addObject:@[@0x1015,@(prop)]];p.commands=reads;}
    ICDeviceBrowser *b=[ICDeviceBrowser new];b.delegate=p;b.browsedDeviceTypeMask=ICDeviceTypeMaskCamera|ICDeviceLocationTypeMaskLocal;[b start];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,180*NSEC_PER_SEC),dispatch_get_main_queue(),^{[p finish:@"timeout waiting for camera/PTP"];});
    [[NSRunLoop currentRunLoop]run];
}return 0;}
