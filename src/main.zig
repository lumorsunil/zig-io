const std = @import("std");
const printf = @import("zig_io").printf;
const writeFileByFileName = @import("zig_io").writeFileByFileName;
const writeJsonFile = @import("zig_io").writeJsonFile;
const readJsonFileLeaky = @import("zig_io").readJsonFileLeaky;
const getJsonLine = @import("zig_io").getJsonLine;

const Age = struct { age: u32 };

pub fn main() !void {
    var gpa = std.heap.DebugAllocator(.{ .safety = true }).init;
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    try printf("What is your age? ", .{});
    const age = try getJsonLine(u32, allocator);
    try printf("So your age is: {}\n", .{age});
    try writeJsonFile("age.json", Age{ .age = age }, .{});
    try printf("I wrote your age to age.json.\n", .{});
    const ageJson = try readJsonFileLeaky(Age, allocator, "age.json", .{});
    try printf("Age JSON: {any}", .{ageJson});
}
