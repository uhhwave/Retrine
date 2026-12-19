// Portions adapted from SpyGdev/Clover, commit 3c1fc529d5a4b653ba562360229e7c3407057da1 (GPL-3.0).
#import "Draft.h"
#import "SGPortContract.h"
#import "Core/SGCore.h"
#import <zlib.h>
#import "clover_wgsl.h"
#import <CommonCrypto/CommonDigest.h>


static unsigned u16(const uint8_t *b) { return b[0] | (b[1] << 8); }
static unsigned u32(const uint8_t *b) { return u16(b) | (u16(b+2) << 16); }

// Read just the two draft files (optionally in one enclosing directory).
// Central-directory sizes also work for archives using data descriptors.
static NSDictionary *draftFiles(NSData *zip) {
    const uint8_t *b = zip.bytes;
    NSUInteger n = zip.length;
    if (n < 22 || n > 8*1024*1024) return nil;
    NSUInteger end = n-22;
    while (u32(b+end) != 0x06054b50 || end+22+u16(b+end+20) != n) {
        if (!end || n-end > 65557) return nil;
        end--;
    }
    NSUInteger count = u16(b+end+10), offset = u32(b+end+16);
    if (count > 128 || offset + u32(b+end+12) != end || u32(b+end+4)) return nil;
    NSMutableDictionary *files = [NSMutableDictionary dictionary];
    NSString *parent = nil;
    for (NSUInteger i=0; i<count; i++) {
        if (offset+46 > end || u32(b+offset) != 0x02014b50) return nil;
        const uint8_t *h = b+offset;
        NSUInteger len = u16(h+28);
        offset += 46 + len + u16(h+30) + u16(h+32);
        if (offset > end) return nil;
        NSString *name = [[NSString alloc] initWithBytes:h+46 length:len encoding:NSUTF8StringEncoding];
        NSString *file = name.lastPathComponent;
        if (![file isEqual:@"manifest.json"] && ![file isEqual:@"shader.wgsl"]) continue;
        if ([name hasPrefix:@"__MACOSX/"]) continue;
        if (files[file] || [name hasPrefix:@"/"] || [name.pathComponents containsObject:@".."] ||
            (parent && ![parent isEqual:name.stringByDeletingLastPathComponent])) return nil;
        parent = name.stringByDeletingLastPathComponent;
        NSUInteger pos = u32(h+42), size = u32(h+24), packed = u32(h+20);
        if (!size || size > ([file isEqual:@"manifest.json"] ? 16384 : 131072) ||
            (u16(h+8)&1) || pos+30 > end || u32(b+pos) != 0x04034b50) return nil;
        pos += 30 + u16(b+pos+26) + u16(b+pos+28);
        if (pos+packed > end) return nil;
        NSMutableData *out = [NSMutableData dataWithLength:size];
        if (u16(h+10) == 0 && size == packed) memcpy(out.mutableBytes,b+pos,size);
        else if (u16(h+10) == 8) {
            z_stream stream = {.next_in=(Bytef *)(b+pos), .avail_in=(uInt)packed,
                               .next_out=out.mutableBytes, .avail_out=(uInt)size};
            if (inflateInit2(&stream,-MAX_WBITS) != Z_OK) return nil;
            int status = inflate(&stream,Z_FINISH);
            inflateEnd(&stream);
            if (status != Z_STREAM_END || stream.total_out != size || stream.total_in != packed) return nil;
        } else return nil;
        if (crc32(0,out.bytes,(uInt)size) != u32(h+16)) return nil;
        files[file] = out;
    }
    return files.count == 2 ? files : nil;
}

static NSString *const contract =
@"struct CloverFrame {\n"
" resolution:vec2f, focus:vec2f, focusRadius:f32, time:f32, deltaTime:f32, frameIndex:u32,\n"
" motion:f32, level:f32, bass:f32, mid:f32, treble:f32, beat:f32, beatCount:f32, bpm:f32,\n"
" energy:f32, brightness:f32, position:f32, duration:f32, progress:f32, playing:f32,\n"
" sinceTrackChange:f32, trackSeed:f32, tilt:vec2f, clipReady:f32, textReady:f32, textAspect:vec4f,\n"
" color0:vec4f, color1:vec4f, color2:vec4f, accent:vec4f,\n"
" paramSlots:array<vec4f,4>, paramSlotsMore:array<vec4f,4>, safeArea:vec4f, isTablet:f32,\n"
" aspectRatio:f32, pixelsPerPoint:f32, landscape:f32, tiltSmooth:vec2f, levelSmooth:f32, bassSmooth:f32,\n"
" beatPhase:f32, beatConfidence:f32, tap:vec4f, tapElement:i32, sinceTouch:f32, tapCount:f32, newTaps:f32,\n"
"}\n"
"@group(0) @binding(0) var<uniform> frame:CloverFrame;\n"
"@group(0) @binding(1) var cloverSampler:sampler;\n"
"@group(0) @binding(2) var cloverCoverTexture:texture_2d<f32>;\n"
"@group(0) @binding(3) var cloverClipTexture:texture_2d<f32>;\n"
"@group(0) @binding(4) var cloverTextTexture:texture_2d<f32>;\n"
"@group(0) @binding(5) var cloverSoundTexture:texture_2d<f32>;\n"
"@group(0) @binding(6) var cloverPreviousTexture:texture_2d<f32>;\n"
"@group(0) @binding(7) var cloverStateTexture:texture_2d<f32>;\n"
"const CLOVER_PI=3.14159265359f; const CLOVER_TAU=6.28318530718f;\n"
"const CLOVER_ELEMENTS=32i; const CLOVER_STATE_SLOTS=16u;\n"
"fn cloverPoint(uv:vec2f)->vec2f {return (uv-frame.focus)*frame.resolution*cloverPixel();}\n"
"fn cloverPixel()->f32 {return 2.0/min(frame.resolution.x,frame.resolution.y);}\n"
"fn cloverSafeArea(uv:vec2f)->f32 {let size=frame.resolution/frame.pixelsPerPoint;"
"return select(0.,1.,all(uv>=frame.safeArea.wz/size)&&all(uv<=vec2f(1)-frame.safeArea.yx/size));}\n"
"fn cloverText(p:vec2f,row:i32)->f32 {if(row<0||row>2||any(p<vec2f(0))||p.y>1.||p.x>frame.textAspect[row]){return 0.;}"
"return textureSampleLevel(cloverTextTexture,cloverSampler,vec2f(p.x/16.,(f32(row)+1.-p.y)/3.),0.).r;}\n"
"fn cloverHash(p:vec2f)->f32 {var q=fract(p.xyx*0.1031);q+=vec3f(dot(q,q.yzx+vec3f(33.33)));return fract((q.x+q.y)*q.z);}\n"
"fn cloverNoise(p:vec2f)->f32 {let i=floor(p);let f=fract(p);let t=f*f*(vec2f(3)-2.0*f);"
"return mix(mix(cloverHash(i),cloverHash(i+vec2f(1,0)),t.x),mix(cloverHash(i+vec2f(0,1)),cloverHash(i+vec2f(1)),t.x),t.y);}\n"
"fn cloverUV(p:vec2f)->vec2f {return vec2f(p.x,1.0-p.y);}\n"
"fn cloverCover(p:vec2f)->vec4f {return textureSampleLevel(cloverCoverTexture,cloverSampler,cloverUV(p),0.0);}\n"
"fn cloverClip(p:vec2f)->vec4f {return textureSampleLevel(cloverClipTexture,cloverSampler,cloverUV(p),0.0);}\n"
"fn cloverArtwork(p:vec2f)->vec4f {let s=vec2f(textureDimensions(cloverClipTexture));"
"return mix(cloverCover(p),cloverClip((p-vec2f(0.5))*min(s.x,s.y)/s+vec2f(0.5)),frame.clipReady);}\n"
"fn cloverPrevious(p:vec2f)->vec4f {return textureSampleLevel(cloverPreviousTexture,cloverSampler,cloverUV(p),0.0);}\n"
"fn cloverSpectrum(x:f32)->f32 {return textureSampleLevel(cloverSoundTexture,cloverSampler,vec2f((clamp(x,0.,1.)*127.+0.5)/256.,0.25),0.).x;}\n"
"fn cloverWave(x:f32)->f32 {return textureSampleLevel(cloverSoundTexture,cloverSampler,vec2f((clamp(x,0.,1.)*255.+0.5)/256.,0.75),0.).x;}\n"
"fn cloverParam(i:i32)->f32 {let n=clamp(i,0,31);if(n<16){return frame.paramSlots[n/4][n%4];}return frame.paramSlotsMore[(n-16)/4][n%4];}\n"
"fn cloverState(i:u32)->vec4f {return textureLoad(cloverStateTexture,vec2i(i32(i%16u),0),0);}\n"
"@vertex fn cloverVertex(@builtin(vertex_index) i:u32)->@builtin(position) vec4f {"
"return vec4f(vec2f(f32((i<<1u)&2u),f32(i&2u))*2.0-vec2f(1),0,1);}\n";

static NSString *libraryCode(NSArray *libs) {
    if (![libs isKindOfClass:NSArray.class]) return nil;
    NSMutableOrderedSet *keys = [NSMutableOrderedSet orderedSet];
    for (NSString *name in libs) {
        if (![name isKindOfClass:NSString.class]) return nil;
        NSString *key = [name hasSuffix:@"@1"] ? [name substringToIndex:name.length-2] : name;
        if (![@[@"hash",@"noise",@"sdf",@"color",@"ease"] containsObject:key]) return nil;
        [keys addObject:key];
    }
    NSMutableString *s = [NSMutableString string];
    if ([keys containsObject:@"hash"]) [s appendString:
        @"fn cloverPcg(x:u32)->u32{let a=x*747796405u+2891336453u;let b=((a>>((a>>28u)+4u))^a)*277803737u;return (b>>22u)^b;}\n"
        "fn cloverHashBits(x:f32)->u32{return select(bitcast<u32>(x),0u,x==0.);}\n"
        "fn cloverHashUnit(x:u32)->f32{return f32(cloverPcg(x)>>8u)/16777216.;}\n"
        "fn cloverHash11(x:f32)->f32{return cloverHashUnit(cloverHashBits(x));}\n"
        "fn cloverHash21(p:vec2f)->f32{return cloverHashUnit(cloverPcg(cloverHashBits(p.x))^cloverHashBits(p.y));}\n"
        "fn cloverHash22(p:vec2f)->vec2f{return vec2f(cloverHash21(p),cloverHash21(p.yx+vec2f(19.1)));}\n"
        "fn cloverHash33(p:vec3f)->vec3f{let h=cloverPcg(cloverHashBits(p.x)^cloverPcg(cloverHashBits(p.y)))^cloverHashBits(p.z);return vec3f(cloverHashUnit(h),cloverHashUnit(h+1u),cloverHashUnit(h+2u));}\n"];
    if ([keys containsObject:@"noise"]) [s appendString:
        @"fn cloverGradient2(p:vec2f)->vec2f{let a=cloverHash(p)*CLOVER_TAU;return vec2f(cos(a),sin(a));}\n"
        "fn cloverPerlin(p:vec2f)->f32{let i=floor(p);let f=fract(p);let t=smoothstep(vec2f(0),vec2f(1),f);let a=vec2f(1,0);let b=a.yx;"
        "return 1.4142*mix(mix(dot(cloverGradient2(i),f),dot(cloverGradient2(i+a),f-a),t.x),mix(dot(cloverGradient2(i+b),f-b),dot(cloverGradient2(i+a+b),f-a-b),t.x),t.y);}\n"
        "fn cloverFbm(p:vec2f,octaves:i32)->f32{var q=p;var v=0.;var a=.5;for(var i=0;i<min(octaves,12);i++){v+=a*cloverPerlin(q);a*=.5;q*=2.03;}return v;}\n"
        "fn cloverNoise3(p:vec3f)->f32{let q=p.xy+floor(p.z)*vec2f(37,17);return mix(cloverNoise(q),cloverNoise(q+vec2f(37,17)),smoothstep(0.,1.,fract(p.z)))*2.-1.;}\n"];
    if ([keys containsObject:@"sdf"]) [s appendString:
        @"fn cloverRotate(p:vec2f,a:f32)->vec2f{return p*cos(a)+vec2f(-p.y,p.x)*sin(a);}\n"
        "fn cloverSdCircle(p:vec2f,r:f32)->f32{return length(p)-r;}\n"
        "fn cloverSdBox(p:vec2f,b:vec2f)->f32{let q=abs(p)-b;return length(max(q,vec2f(0)))+min(max(q.x,q.y),0.);}\n"
        "fn cloverSdRoundBox(p:vec2f,b:vec2f,r:f32)->f32{return cloverSdBox(p,b-vec2f(r))-r;}\n"
        "fn cloverSdSegment(p:vec2f,a:vec2f,b:vec2f)->f32{let v=b-a;return length(p-a-v*clamp(dot(p-a,v)/max(dot(v,v),1e-10),0.,1.));}\n"
        "fn cloverSdRing(p:vec2f,r:f32,w:f32)->f32{return abs(length(p)-r)-w;}\n"
        "fn cloverOpUnion(a:f32,b:f32)->f32{return min(a,b);} fn cloverOpSubtract(a:f32,b:f32)->f32{return max(a,-b);}\n"
        "fn cloverOpIntersect(a:f32,b:f32)->f32{return max(a,b);} fn cloverOpOutline(d:f32,w:f32)->f32{return abs(d)-w;}\n"
        "fn cloverOpSmoothUnion(a:f32,b:f32,k:f32)->f32{let h=clamp(.5+.5*(b-a)/max(k,.000001),0.,1.);return mix(b,a,h)-k*h*(1.-h);}\n"
        "fn cloverFill(d:f32,edge:f32)->f32{return 1.-smoothstep(-edge,edge,d);}\n"];
    if ([keys containsObject:@"color"]) [s appendString:
        @"fn cloverLuminance(c:vec3f)->f32{return dot(c,vec3f(.2126,.7152,.0722));}\n"
        "fn cloverPalette(t:f32,a:vec3f,b:vec3f,c:vec3f,d:vec3f)->vec3f{return a+b*cos(CLOVER_TAU*(c*t+d));}\n"
        "fn cloverHsv(c:vec3f)->vec3f{let p=abs(fract(vec3f(c.x)+vec3f(0.,.6666667,.3333333))*6.-vec3f(3));return c.z*mix(vec3f(1),clamp(p-vec3f(1),vec3f(0),vec3f(1)),c.y);}\n"
        "fn cloverToLinear(c:vec3f)->vec3f{return select(pow((c+vec3f(.055))/1.055,vec3f(2.4)),c/12.92,c<=vec3f(.04045));}\n"
        "fn cloverToSrgb(c:vec3f)->vec3f{return select(1.055*pow(max(c,vec3f(0)),vec3f(1./2.4))-vec3f(.055),12.92*c,c<=vec3f(.0031308));}\n"];
    if ([keys containsObject:@"ease"]) [s appendString:
        @"fn cloverEaseInQuad(t:f32)->f32{return t*t;} fn cloverEaseOutQuad(t:f32)->f32{return t*(2.-t);}\n"
        "fn cloverEaseInOutQuad(t:f32)->f32{return select(1.-2.*(1.-t)*(1.-t),2.*t*t,t<.5);}\n"
        "fn cloverEaseInCubic(t:f32)->f32{return t*t*t;} fn cloverEaseOutCubic(t:f32)->f32{return 1.-cloverEaseInCubic(1.-t);}\n"
        "fn cloverEaseInOutCubic(t:f32)->f32{return select(1.-4.*cloverEaseInCubic(1.-t),4.*cloverEaseInCubic(t),t<.5);}\n"
        "fn cloverEaseInOutSine(t:f32)->f32{return .5-.5*cos(CLOVER_PI*t);}\n"
        "fn cloverSmootherstep(a:f32,b:f32,x:f32)->f32{let t=clamp((x-a)/(b-a),0.,1.);return t*t*t*(t*(6.*t-15.)+10.);}\n"];
    return s;
}

static NSString *layoutCode(void) {
    NSArray *names = [@"COVER TITLE ARTIST CONTEXT CLOSE MORE PROGRESS KNOB ELAPSED REMAINING PLAY PREVIOUS NEXT SHUFFLE REPEAT LIKE LYRICS QUEUE DEVICES SHARE CONTROLS LYRICS_CARD" componentsSeparatedByString:@" "];
    NSMutableString *code = [NSMutableString string];
    for (NSUInteger i=0;i<names.count;i++)
        [code appendFormat:@"const CLOVER_ELEMENT_%@=%lui;\n",names[i],(unsigned long)i];
    // The host exposes the actual cover but no stable title or transport views.
    // Estimate their bands beneath it in portrait; absent elements have zero area.
    [code appendString:
    @"fn cloverRectSdf(uv:vec2f,r:vec4f,radius:f32)->f32 {"
    "if(any(r.zw<=vec2f(0))){return 10000.;}"
    "let scale=frame.resolution*cloverPixel();let h=r.zw*scale*0.5;"
    "let k=clamp(radius,0.,min(h.x,h.y));let q=abs((uv-r.xy)*scale-h)-h+vec2f(k);"
    "return length(max(q,vec2f(0)))+min(max(q.x,q.y),0.)-k;}\n"
    "fn cloverElement(i:i32)->vec4f{return frame.elementRects[clamp(i,0,31)];}\n"
    "fn cloverElementState(i:i32)->vec4f{return frame.elementStates[clamp(i,0,31)];}\n"
    "fn cloverElementSdf(uv:vec2f,i:i32,r:f32)->f32{return cloverRectSdf(uv,cloverElement(i),r);}\n"
    "fn cloverInside(uv:vec2f,i:i32)->f32{return select(0.,1.,cloverElementSdf(uv,i,0.)<=0.);}\n"
    "fn cloverElementUv(uv:vec2f,i:i32)->vec2f{let r=cloverElement(i);return (uv-r.xy)/max(r.zw,vec2f(.000001));}\n"
    ];
    return code;
}

static NSString *paramsCode(NSArray *params, NSUInteger capacity) {
    NSMutableString *fields = [NSMutableString string], *assign = [NSMutableString string];
    NSUInteger slot = 0;
    for (NSMutableDictionary *param in params) {
        if (![param isKindOfClass:NSDictionary.class]) return nil;
        NSString *key = param[@"id"], *type = param[@"type"];
        if (![key isKindOfClass:NSString.class] || [key rangeOfString:@"^[a-z][a-zA-Z0-9]{0,31}$"
            options:NSRegularExpressionSearch].length != key.length || !key.length ||
            ![@[@"float",@"toggle",@"choice",@"color"] containsObject:type]) return nil;
        BOOL rgb = [type isEqual:@"color"], choice = [type isEqual:@"choice"];
        param[@"slot"] = @(slot);
        NSString *scalar = rgb ? @"vec3f" : choice ? @"i32" : @"f32";
        [fields appendFormat:@"%@:%@,\n",key,scalar];
        [assign appendFormat:@"params.%@=%@(cloverParam(%lu)",key,scalar,(unsigned long)slot++];
        if (rgb) {
            [assign appendFormat:@",cloverParam(%lu),cloverParam(%lu)",(unsigned long)slot,(unsigned long)slot+1];
            slot += 2;
        }
        if (slot > capacity) return nil;
        [assign appendString:@");\n"];
    }
    if (!slot) return @"fn cloverParams() {}\n";
    return [NSString stringWithFormat:@"struct CloverParams {%@}\nvar<private> params:CloverParams;\nfn cloverParams(){%@}\n",fields,assign];
}

NSData *CloverDraftPackage(NSData *zip, NSString **problem) {
    NSDictionary *files = draftFiles(zip);
    if (!files) { *problem = SGL(@"clover.draft.zip", @"Choose a valid draft ZIP containing manifest.json and shader.wgsl (16 KB and 128 KB maximum)."); return nil; }
    NSDictionary *meta = [NSJSONSerialization JSONObjectWithData:files[@"manifest.json"] options:NSJSONReadingMutableContainers error:nil];
    NSString *source = [[NSString alloc] initWithData:files[@"shader.wgsl"] encoding:NSUTF8StringEncoding];
    if (![meta isKindOfClass:NSDictionary.class] || ![meta[@"contract"] isEqual:@1] ||
        ![meta[@"name"] isKindOfClass:NSString.class] || ![meta[@"name"] length] || [meta[@"name"] length]>40 ||
        !source.length || [source containsString:@"\0"] || (meta[@"kind"] && ![meta[@"kind"] isEqual:@"player"])) {
        *problem = SGL(@"clover.draft.source", @"Expected a Contract 1 player manifest and UTF-8 WGSL source."); return nil;
    }
    NSArray *uses = meta[@"uses"] ?: @[], *params = meta[@"params"] ?: @[];
    NSString *libraries = libraryCode(meta[@"libs"] ?: @[]);
    if (![uses isKindOfClass:NSArray.class] || ![params isKindOfClass:NSArray.class] || !libraries ||
        (meta[@"images"] && ![meta[@"images"] isEqual:@[]]) || (meta[@"texts"] && ![meta[@"texts"] isEqual:@[]])) {
        *problem = SGL(@"clover.draft.export", @"This draft needs a Workshop export with generated Metal. Check libraries, images and labels."); return nil;
    }
    for (id use in uses) {
        if (![@[@"state",@"smooth",@"phase",@"tilt",@"touch",@"layout",@"previous",@"clip",@"params32",@"device",@"choice"] containsObject:use]) {
            *problem = [NSString stringWithFormat:SGL(@"clover.draft.feature", @"Unsupported draft feature: %@. Import a generated Workshop JSON instead."), use]; return nil;
        }
    }
    NSString *paramsWGSL = paramsCode(params,[uses containsObject:@"params32"] ? 32 : 16);
    if (!paramsWGSL || [source containsString:@"@"]) {
        *problem = SGL(@"clover.draft.params", @"Invalid parameters or WGSL attributes. Clover supplies the shader entry points and bindings."); return nil;
    }
    NSMutableString *module = [contract mutableCopy];
    [module appendString:libraries];
    if ([uses containsObject:@"layout"] || [libraries containsString:@"cloverSdBox"]) {
        [module replaceOccurrencesOfString:@"newTaps:f32," withString:@"newTaps:f32,elementRects:array<vec4f,32>,elementStates:array<vec4f,32>,"
            options:0 range:NSMakeRange(0,module.length)];
        [module appendString:layoutCode()];
    }
    [module appendString:paramsWGSL];
    source = SGPortContractSource(source, YES);
    [module appendString:source];
    [module appendString:@"\n@fragment fn cloverFragment(@builtin(position) pixel:vec4f)->@location(0) vec4f {"
        "cloverParams();let c=clover(cloverUV(pixel.xy/frame.resolution));return vec4f(clamp(c.rgb,vec3f(0),vec3f(1)),1);}\n"];
    if ([uses containsObject:@"state"]) [module appendString:
        @"@fragment fn cloverStateFragment(@builtin(position) pos:vec4f)->@location(0) vec4f {"
        "cloverParams();let slot=u32(pos.x);let v=cloverUpdate(slot,cloverState(slot));"
        "return select(vec4f(0),v,abs(v)<=vec4f(3.4028234e38));}\n"];
    char *error = NULL, *metal = clover_msl(module.UTF8String,&error);
    if (!metal) {
        *problem = SGL(@"clover.draft.compile", @"WGSL compilation failed.");
        if ([source rangeOfString:@"\\b(cloverKey|frame\\s*\\.\\s*key)\\b" options:NSRegularExpressionSearch].length)
            *problem = [NSString stringWithFormat:SGL(@"clover.draft.feature", @"Unsupported draft feature: %@. Import a generated Workshop JSON instead."), @"cloverKey"];
        if (error) SGLog(@"Clover: %s", error);
        if (error) clover_free(error);
        return nil;
    }
    NSString *msl = [NSString stringWithUTF8String:metal];
    clover_free(metal);
    NSData *name = [meta[@"name"] dataUsingEncoding:NSUTF8StringEncoding];
    uint8_t digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(name.bytes,(CC_LONG)name.length,digest);
    NSMutableString *identifier = [NSMutableString stringWithString:@"clover-"];
    for (int i=0; i<12; i++) [identifier appendFormat:@"%02x",digest[i]];
    return [NSJSONSerialization dataWithJSONObject:@{@"shader":@{@"id":identifier,@"name":meta[@"name"],
        @"manifest":meta,@"msl":msl}} options:NSJSONWritingPrettyPrinted error:nil];
}
