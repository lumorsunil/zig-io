const std = @import("std");
const printf = @import("zig_io").printf;
const writeFileByFileName = @import("zig_io").writeFileByFileName;
const writeJsonFile = @import("zig_io").writeJsonFile;
const readJsonFileLeaky = @import("zig_io").readJsonFileLeaky;
const getJsonLine = @import("zig_io").getJsonLine;

const Age = struct { age: u32 };

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    const io = init.io;
    const environ_map = init.environ_map;

    try printf(io, "What is your age? ", .{});
    const age = try getJsonLine(io, u32, allocator);
    try printf(io, "So your age is: {}\n", .{age});
    try writeJsonFile(io, "age.json", Age{ .age = age }, .{});
    try printf(io, "I wrote your age to age.json.\n", .{});
    const ageJson = try readJsonFileLeaky(Age, io, environ_map, allocator, "age.json", .{});
    try printf(io, "Age JSON: {any}", .{ageJson});
}
