const std = @import("std");
pub const reportJsonError = @import("json-error.zig").reportJsonError;

const File = std.Io.File;
const Dir = std.Io.Dir;

pub fn writeFile(io: std.Io, file: File, comptime fmt: []const u8, args: anytype) !void {
    var buffer: [1024 * 4]u8 = undefined;
    var writer = file.writer(io, &buffer);
    try writer.interface.print(fmt, args);
    try writer.interface.flush();
}

pub fn readFile(allocator: std.mem.Allocator, file: File) ![]u8 {
    var buffer: [1024 * 4]u8 = undefined;
    var reader = file.reader(&buffer);
    const result = try reader.interface.allocRemaining(allocator, .unlimited);
    return result;
}

pub fn printf(io: std.Io, comptime fmt: []const u8, args: anytype) !void {
    try writeFile(io, File.stdout(), fmt, args);
}

pub fn getLine(allocator: std.mem.Allocator) ![]const u8 {
    var buffer: [1024]u8 = undefined;
    var stdin = File.stdin().reader(&buffer);
    const line = try stdin.interface.takeDelimiterExclusive('\n');
    const trimmed = std.mem.trimEnd(u8, line, "\r");
    return try allocator.dupe(u8, trimmed);
}

pub fn getJsonLine(io: std.Io, comptime T: type, allocator: std.mem.Allocator) !T {
    var buffer: [1024]u8 = undefined;
    var stdin: File.Reader = .init(.stdin(), io, &buffer);
    const line = try stdin.interface.takeDelimiterExclusive('\n');
    const trimmed = std.mem.trimEnd(u8, line, "\r");
    return try std.json.parseFromSliceLeaky(T, allocator, trimmed, .{});
}

pub const ReadFileOptions = struct {
    dir: ?Dir = null,

    pub fn getDir(self: ReadFileOptions) Dir {
        return self.dir orelse std.fs.cwd();
    }
};

pub fn readFileByFileName(
    allocator: std.mem.Allocator,
    fileName: []const u8,
    options: ReadFileOptions,
) ![]const u8 {
    const dir = options.dir orelse std.fs.cwd();
    const file = dir.openFile(fileName, .{}) catch |err| {
        std.log.err("Could not open file \"{s}\": {}", .{ fileName, err });
        return err;
    };
    defer file.close();
    return readFile(allocator, file) catch |err| {
        std.log.err("Could not read file \"{s}\": {}", .{ fileName, err });
        return err;
    };
}

pub const WriteFileOptions = struct {
    dir: ?Dir = null,
};

pub fn writeFileByFileName(
    io: std.Io,
    fileName: []const u8,
    comptime fmt: []const u8,
    args: anytype,
    options: WriteFileOptions,
) !void {
    const dir = options.dir orelse Dir.cwd();
    const file = dir.createFile(io, fileName, .{}) catch |err| {
        std.log.err("Could not create file \"{s}\": {}", .{ fileName, err });
        return err;
    };
    defer file.close(io);
    writeFile(io, file, fmt, args) catch |err| {
        std.log.err("Could not write to file \"{s}\": {}", .{ fileName, err });
        return err;
    };
}

pub fn writeJsonFile(
    io: std.Io,
    fileName: []const u8,
    data: anytype,
    options: WriteFileOptions,
) !void {
    try writeFileByFileName(io, fileName, "{f}", .{std.json.fmt(data, .{})}, options);
}

const ReadJsonContext = struct {
    io: std.Io,
    environ_map: *const std.process.Environ.Map,
    buffer: [1024 * 4]u8 = undefined,
    options: ReadJsonFileOptions,
    fileName: []const u8,

    pub fn init(
        io: std.Io,
        environ_map: *const std.process.Environ.Map,
        fileName: []const u8,
        options: ReadJsonFileOptions,
    ) ReadJsonContext {
        return .{
            .io = io,
            .environ_map = environ_map,
            .fileName = fileName,
            .options = options,
        };
    }

    const Reader = struct {
        file: File = undefined,
        fileReader: File.Reader = undefined,
        jsonReader: std.json.Reader = undefined,

        pub fn prepare(
            self: *Reader,
            allocator: std.mem.Allocator,
            context: *ReadJsonContext,
        ) !void {
            const io = context.io;
            const environ_map = context.environ_map;
            const dir = context.options.getDir();
            self.file = dir.openFile(io, context.fileName, .{}) catch |err| {
                const relative = relativeToCwd(io, environ_map, allocator, dir, context.fileName) catch return err;
                std.log.err("Could not open file \"{s}\": {}", .{ relative, err });
                return err;
            };

            self.fileReader = self.file.reader(io, &context.buffer);
            self.jsonReader = std.json.Reader.init(allocator, &self.fileReader.interface);
        }

        pub fn deinit(self: *Reader, io: std.Io) void {
            self.jsonReader.deinit();
            self.file.close(io);
        }
    };

    /// Only call this once.
    pub fn readLeaky(
        self: *ReadJsonContext,
        comptime T: type,
        allocator: std.mem.Allocator,
    ) !T {
        const io = self.io;
        var reader = Reader{};
        try reader.prepare(allocator, self);
        defer reader.deinit(io);

        return std.json.parseFromTokenSourceLeaky(
            T,
            allocator,
            &reader.jsonReader,
            self.options.parseOptions,
        ) catch |err| {
            self.reportParseJsonError(allocator, reader, err);
            return err;
        };
    }

    /// Only call this once.
    pub fn readArena(
        self: *ReadJsonContext,
        comptime T: type,
        allocator: std.mem.Allocator,
    ) !std.json.Parsed(T) {
        var reader = Reader{};
        try reader.prepare(allocator, self);
        defer reader.deinit();

        return std.json.parseFromTokenSource(
            T,
            allocator,
            &reader.jsonReader,
            self.options.parseOptions,
        ) catch |err| {
            self.reportParseJsonError(allocator, reader, err);
            return err;
        };
    }

    fn reportParseJsonError(
        self: ReadJsonContext,
        allocator: std.mem.Allocator,
        reader: Reader,
        err: anyerror,
    ) void {
        const io = self.io;
        const environ_map = self.environ_map;
        const dir = self.options.getDir();
        const relative = relativeToCwd(io, environ_map, allocator, dir, self.fileName) catch return;
        std.log.err("Could not read json file \"{s}\": {}", .{ relative, err });
        reportJsonError(io, reader.jsonReader, err);
    }
};

fn GetDir(comptime T: type) fn (self: T) Dir {
    return struct {
        pub fn getDir(self: T) Dir {
            return self.dir orelse Dir.cwd();
        }
    }.getDir;
}

pub const ReadJsonFileOptions = struct {
    dir: ?Dir = null,
    parseOptions: std.json.ParseOptions = .{},

    pub const getDir = GetDir(@This());
};

pub fn readJsonFileLeaky(
    comptime T: type,
    io: std.Io,
    environ_map: *const std.process.Environ.Map,
    allocator: std.mem.Allocator,
    fileName: []const u8,
    options: ReadJsonFileOptions,
) !T {
    var readJsonContext = ReadJsonContext.init(io, environ_map, fileName, options);
    return try readJsonContext.readLeaky(T, allocator);
}

pub fn readJsonFileArena(
    comptime T: type,
    allocator: std.mem.Allocator,
    fileName: []const u8,
    options: ReadJsonFileOptions,
) !std.json.Parsed(T) {
    var readJsonContext = ReadJsonContext.init(fileName, options);
    return readJsonContext.readArena(T, allocator);
}

pub fn relativeToCwd(
    io: std.Io,
    environ_map: *const std.process.Environ.Map,
    allocator: std.mem.Allocator,
    dir: Dir,
    fileName: []const u8,
) ![]const u8 {
    var dirBuffer: [std.posix.PATH_MAX]u8 = undefined;
    var cwdBuffer: [std.posix.PATH_MAX]u8 = undefined;

    const absoluteDirPathLen = dir.realPath(io, &dirBuffer) catch |err_| {
        std.log.err("Could not call realpath to display filename, relative filename to dir \"{s}\": {}", .{ fileName, err_ });
        return err_;
    };
    const absoluteDirPath = dirBuffer[0..absoluteDirPathLen];
    const absoluteCwdPathLen = Dir.cwd().realPath(io, &cwdBuffer) catch |err_| {
        std.log.err("Could not call realpath to display filename, relative filename to dir \"{s}\": {}", .{ fileName, err_ });
        return err_;
    };
    const absoluteCwdPath = dirBuffer[0..absoluteCwdPathLen];
    const absoluteFileName = std.fs.path.join(
        allocator,
        &.{ absoluteDirPath, fileName },
    ) catch |err_| {
        std.log.err("Could not allocate absolute filename, relative filename to dir \"{s}\": {}", .{ fileName, err_ });
        return err_;
    };

    return std.fs.path.relative(allocator, ".", environ_map, absoluteCwdPath, absoluteFileName);
}
