const std = @import("std");
const Io = std.Io;
const File = Io.File;

pub fn reportJsonError(io: Io, reader: std.json.Reader, err: anyerror) void {
    var buffer: [1024]u8 = undefined;
    var stdoutWriter = File.stdout().writer(io, &buffer);
    const stdout = &stdoutWriter.interface;
    defer stdout.flush() catch |err_| std.log.err("Could not flush: {}", .{err_});

    const input = reader.scanner.input;
    const cursor = reader.scanner.cursor;

    std.log.err("Error parsing json at {}: {}", .{ cursor, err });
    const line, const startIdx = getReportSlice(input, cursor, 40);
    std.log.err("Input: {s}", .{line});
    for (0..cursor - startIdx + "error: Input: ".len) |_| {
        stdout.writeAll(" ") catch unreachable;
    }
    stdout.writeAll("^\n") catch unreachable;
}

fn getReportSlice(
    slice: []const u8,
    offset: usize,
    padding: usize,
) struct { []const u8, usize } {
    const endOfLineIdx = std.mem.indexOfScalarPos(u8, slice, offset, '\n') orelse slice.len;
    const startOfLineIdx = for (0..offset) |i| {
        if (slice[offset - i - 1] == '\n') break (offset - i - 1) + 1;
    } else 0;

    const endOfPaddingIdx = @min(slice.len, offset + padding);
    const startOfPaddingIdx = if (padding > offset) 0 else offset - padding;

    const startOfSlice = @max(startOfLineIdx, startOfPaddingIdx);
    const endOfSlice = @min(endOfLineIdx, endOfPaddingIdx);

    return .{ slice[startOfSlice..endOfSlice], startOfSlice };
}
