#import <Foundation/Foundation.h>
#include <fcntl.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>
#include "crash-reader.h"

static NSDictionary *dictionary(id value) {
    return [value isKindOfClass:NSDictionary.class] ? value : nil;
}

static NSArray *array(id value) {
    return [value isKindOfClass:NSArray.class] ? value : nil;
}

static NSDictionary *record_at(NSArray *records, id index) {
    if (![index isKindOfClass:NSNumber.class]) return nil;
    NSUInteger n = [index unsignedIntegerValue];
    return n < records.count ? dictionary(records[n]) : nil;
}

/* Share only short identifiers. Paths, exception messages, memory contents,
   thread names and launch arguments never enter the preview. */
static NSString *token(id value) {
    if (![value isKindOfClass:NSString.class] || ![value length] || [value length] > 96)
        return nil;
    const char *s = [value UTF8String];
    const char *chars = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_.+-";
    return strlen(s) == [value length] && strspn(s, chars) == strlen(s) ? value : nil;
}

static NSString *uuid(id value) {
    if (![value isKindOfClass:NSString.class] || [value length] != 36) return nil;
    return [[[NSUUID alloc] initWithUUIDString:value] UUIDString];
}

// macOS can redact the bundle directory as "*" in procPath. Only match
// temporary roots, so moves and upgrades of installed apps still qualify.
static BOOL temporary_install(id path) {
    if (![path isKindOfClass:NSString.class]) return NO;
    if ([path hasPrefix:@"/private/"]) path = [path substringFromIndex:[@"/private" length]];
    if ([path hasPrefix:@"/tmp/"] || [path hasPrefix:@"/var/tmp/"]) return YES;
    return [path hasPrefix:@"/var/folders/"] && [path containsString:@"/T/"];
}

static BOOL test_run(NSDictionary *header, NSDictionary *crash) {
    NSArray *threads = array(crash[@"threads"]);
    for (id thread in threads)
        if ([@X2C_TEST_THREAD isEqual:dictionary(thread)[@"name"]]) return YES;

    // Older MDEdit window checks could abort in AppKit before opening a window.
    if (![header[@"bundleID"] isEqual:@"org.flake.mdedit"]) return NO;
    NSDictionary *fault = record_at(threads, crash[@"faultingThread"]);
    for (id entry in array(fault[@"frames"])) {
        NSDictionary *frame = dictionary(entry);
        if (![@"md_native_check" isEqual:frame[@"symbol"]]) continue;
        NSDictionary *image = record_at(array(crash[@"usedImages"]), frame[@"imageIndex"]);
        if ([uuid(header[@"slice_uuid"]) isEqual:uuid(image[@"uuid"])]) return YES;
    }
    return NO;
}

static NSString *summary(NSDictionary *header, NSDictionary *crash, NSString *exe) {
    NSDictionary *reason = dictionary(crash[@"exception"]);
    if (!reason || ![exe isEqual:crash[@"procName"]] || temporary_install(crash[@"procPath"])
        || test_run(header, crash))
        return nil;
    NSString *imageID = uuid(header[@"slice_uuid"]);
    NSString *version = token(header[@"app_version"]);
    NSString *build = token(header[@"build_version"]);
    if (!version || !build || !imageID) return nil;
    NSDictionary *os = dictionary(crash[@"osVersion"]);
    NSMutableString *out = [NSMutableString stringWithFormat:
        @"%@ %@ (build %@)\nPlatform: macOS %@ (%@)\nExecutable UUID: %@\nFailure: %@ %@\n",
        header[@"bundleID"], version, build, token(os[@"build"]) ?: @"unknown",
        token(crash[@"cpuType"]) ?: @"unknown", imageID,
        token(reason[@"type"]) ?: @"unknown", token(reason[@"signal"]) ?: @""];
    NSDictionary *thread = record_at(array(crash[@"threads"]), crash[@"faultingThread"]);
    NSArray *images = array(crash[@"usedImages"]);
    unsigned count = 0;
    for (id entry in array(thread[@"frames"])) {
        NSDictionary *frame = dictionary(entry);
        NSDictionary *image = record_at(images, frame[@"imageIndex"]);
        NSString *frameID = uuid(image[@"uuid"]);
        NSNumber *offset = frame[@"imageOffset"];
        if (!frameID || ![offset isKindOfClass:NSNumber.class]) continue;
        if (!count) [out appendString:@"Faulting thread (image UUID + byte offset):\n"];
        NSString *symbol = token(frame[@"symbol"]);
        [out appendFormat:@"%2u  %@ +0x%llx%@%@\n", count, frameID,
            offset.unsignedLongLongValue, symbol ? @" " : @"", symbol ?: @""];
        if (++count == 32) break;
    }
    return out;
}

/* A .ips contains two JSON documents. Read only the metadata line until
   the identity and date qualify this particular record. */
static NSDictionary *read_record(FILE *stream, size_t length, NSString *bundleID, NSString *exe,
                                 NSDateFormatter *dates, NSString *latest) {
    char line[8192];
    if (!fgets(line, sizeof(line), stream) || !strchr(line, '\n')) return nil;
    size_t count = strlen(line);
    NSData *first = [NSData dataWithBytes:line length:count];
    NSDictionary *header = dictionary([NSJSONSerialization JSONObjectWithData:first options:0 error:NULL]);
    if (![bundleID isEqual:header[@"bundleID"]] || ![exe isEqual:header[@"app_name"]]
        || ![@"309" isEqual:header[@"bug_type"]]) return nil;

    NSString *incident = uuid(header[@"incident_id"]);
    NSString *stamp = header[@"timestamp"];
    if (!incident || ![stamp isKindOfClass:NSString.class]) return nil;
    NSDate *date = [dates dateFromString:stamp];
    // Use the calendar day at the incident's original UTC offset.
    if (!date || [stamp rangeOfString:@"^[0-9]{4}-[0-9]{2}-[0-9]{2} "
                       options:NSRegularExpressionSearch].location == NSNotFound) return nil;
    NSString *key = [NSString stringWithFormat:@"%016lld-%@",
                     llround(date.timeIntervalSince1970 * 1000), incident];
    if ([key compare:latest] != NSOrderedDescending || count >= length) return nil;

    NSMutableData *body = [NSMutableData dataWithLength:length - count];
    if (fread(body.mutableBytes, 1, body.length, stream) != body.length) return nil;
    NSDictionary *crash = dictionary([NSJSONSerialization JSONObjectWithData:body options:0 error:NULL]);
    NSString *text = summary(header, crash, exe);
    if (!text) return nil;
    return @{@"key": key, @"text": text, @"date": [stamp substringToIndex:10],
             @"version": header[@"app_version"]};
}

static NSDictionary *candidate(NSURL *file, NSString *bundleID, NSString *exe,
                               NSDateFormatter *dates, NSString *latest) {
    int fd = open(file.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0) return nil;
    FILE *stream = fdopen(fd, "rb");
    if (!stream) { close(fd); return nil; }
    struct stat st;
    NSDictionary *record = nil;
    if (!fstat(fd, &st) && S_ISREG(st.st_mode) && st.st_size > 0 && st.st_size <= 64*1024*1024)
        record = read_record(stream, (size_t)st.st_size, bundleID, exe, dates, latest);
    fclose(stream);
    return record;
}

int app_crash_read(const char *id, const char *executable, const char *seen,
                   struct crash_report *result) {
    @autoreleasepool {
        NSString *exe = @(executable), *bundleID = @(id);
        NSString *cursor = seen ? @(seen) : @"";
        NSDictionary *output = nil;
        NSString *prefix = [exe stringByAppendingString:@"-"];
        NSURL *directory = [NSURL fileURLWithPath:[NSHomeDirectory()
            stringByAppendingPathComponent:@"Library/Logs/DiagnosticReports"] isDirectory:YES];
        NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtURL:directory
            includingPropertiesForKeys:nil options:NSDirectoryEnumerationSkipsHiddenFiles error:NULL];
        NSDateFormatter *dates = [[NSDateFormatter alloc] init];
        dates.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        dates.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSS Z";
        for (NSURL *file in files) {
            if (![file.lastPathComponent hasPrefix:prefix] || ![file.pathExtension isEqual:@"ips"]) continue;
            NSDictionary *found = candidate(file, bundleID, exe, dates, output[@"key"] ?: cursor);
            if (found) output = found;
        }
        return output && [output[@"key"] getCString:result->key maxLength:sizeof result->key encoding:NSUTF8StringEncoding]
            && [output[@"date"] getCString:result->date maxLength:sizeof result->date encoding:NSUTF8StringEncoding]
            && [output[@"version"] getCString:result->version maxLength:sizeof result->version encoding:NSUTF8StringEncoding]
            && [output[@"text"] getCString:result->text maxLength:sizeof result->text encoding:NSUTF8StringEncoding];
    }
}
