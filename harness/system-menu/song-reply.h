static NSData *songReply(NSString *uri, NSString *albumArtist) {
    NSData *album = SGPBSerialize(@[SGPBString(2, @"Record"), SGPBBytes(3, SGPBSerialize(@[SGPBString(2, albumArtist)]))]);
    NSData *track = SGPBSerialize(@[SGPBBytes(3, album),
        SGPBBytes(4, SGPBSerialize(@[SGPBString(2, @"A")])),
        SGPBBytes(4, SGPBSerialize(@[SGPBString(2, @"B")]))]);
    NSData *any = SGPBSerialize(@[SGPBString(1, @"type.googleapis.com/spotify.metadata.Track"), SGPBBytes(2, track)]);
    NSData *entry = SGPBSerialize(@[SGPBBytes(1, SGPBSerialize(@[SGPBVarint(1, 200)])), SGPBString(2, uri), SGPBBytes(3, any)]);
    return SGPBSerialize(@[SGPBBytes(2, SGPBSerialize(@[SGPBVarint(2, 10), SGPBBytes(3, entry)]))]);
}
