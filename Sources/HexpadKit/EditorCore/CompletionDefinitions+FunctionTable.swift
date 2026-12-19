import Foundation

extension CompletionDefinitions {

    // MARK: - Function table contents

    static let swiftFunctions: [String] = [
        "abs", "append", "assert", "assertionFailure", "contains", "debugPrint",
        "dropFirst", "dropLast", "dump", "fatalError", "filter", "first", "forEach",
        "last", "map", "max", "min", "precondition", "preconditionFailure", "prefix",
        "print", "readLine", "reduce", "removeAll", "reversed", "sorted", "split",
        "suffix"
    ]

    static let pythonFunctions: [String] = [
        "abs", "all", "any", "ascii", "bin", "bool", "bytearray", "bytes", "callable",
        "chr", "classmethod", "complex", "delattr", "dict", "dir", "divmod", "enumerate",
        "Exception", "filter", "float", "format", "frozenset", "getattr", "hasattr",
        "hash", "help", "hex", "id", "IndexError", "input", "int", "isinstance", "iter",
        "KeyError", "len", "list", "map", "max", "memoryview", "min", "next", "object",
        "oct", "open", "ord", "pow", "print", "property", "range", "repr", "reversed",
        "round", "RuntimeError", "set", "setattr", "slice", "sorted", "staticmethod",
        "str", "sum", "super", "tuple", "type", "TypeError", "ValueError", "vars", "zip"
    ]

    static let javascriptFunctions: [String] = [
        "alert", "Array", "atob", "BigInt", "Boolean", "btoa", "clearInterval",
        "clearTimeout", "Date", "debug", "decodeURI", "decodeURIComponent", "encodeURI",
        "encodeURIComponent", "error", "Error", "eval", "fetch", "Function", "info",
        "isFinite", "isNaN", "log", "Map", "Number", "Object", "parseFloat", "parseInt",
        "print", "Promise", "Proxy", "queueMicrotask", "Reflect", "RegExp", "require",
        "requestAnimationFrame", "Set", "setInterval", "setTimeout", "String",
        "structuredClone", "Symbol", "warn", "WeakMap", "WeakSet"
    ]

    static let typescriptFunctions: [String] = javascriptFunctions + [
        "Awaited", "Exclude", "Extract", "InstanceType", "NonNullable", "Omit",
        "Parameters", "Partial", "Pick", "Record", "Readonly", "Required", "ReturnType"
    ]

    static let cFunctions: [String] = [
        "abs", "abort", "acos", "asin", "assert", "atan", "atan2", "atexit", "atoi",
        "atof", "atol", "atoll", "bsearch", "calloc", "ceil", "cos", "exit", "exp",
        "fabs", "fclose", "fflush", "fgetc", "fgets", "floor", "fprintf", "fputc",
        "fputs", "fread", "free", "fscanf", "fseek", "ftell", "fwrite", "getchar",
        "getenv", "isalpha", "isdigit", "islower", "isspace", "isupper", "labs", "log",
        "log10", "malloc", "memchr", "memcmp", "memcpy", "memmove", "memset", "offsetof",
        "perror", "pow", "printf", "putchar", "puts", "qsort", "rand", "realloc",
        "remove", "rename", "rewind", "scanf", "sin", "sinh", "sizeof", "snprintf",
        "sprintf", "sqrt", "srand", "sscanf", "strcat", "strchr", "strcmp", "strcpy",
        "strdup", "strerror", "strlen", "strncat", "strncmp", "strncpy", "strrchr",
        "strstr", "strtok", "system", "tan", "tanh", "tolower", "toupper"
    ]

    static let cppFunctions: [String] = cFunctions + [
        "accumulate", "all_of", "any_of", "begin", "cerr", "cin", "clog", "copy",
        "count", "count_if", "cout", "emplace_back", "end", "endl", "equal_range",
        "erase", "fill", "find", "find_if", "forward", "insert", "iota", "lower_bound",
        "make_pair", "make_shared", "make_unique", "max_element", "min_element", "move",
        "none_of", "pop_back", "push_back", "remove", "replace", "reverse", "rotate",
        "sort", "stable_sort", "stod", "stof", "stoi", "stol", "stoll", "swap",
        "to_string", "to_wstring", "transform", "unique", "upper_bound"
    ]

    static let javaFunctions: [String] = [
        "abs", "add", "append", "ceil", "charAt", "clone", "concat", "contains", "cos",
        "currentTimeMillis", "endsWith", "equals", "equalsIgnoreCase", "floor", "format",
        "get", "hashCode", "indexOf", "isEmpty", "lastIndexOf", "length", "main", "max",
        "min", "nanoTime", "parseDouble", "parseFloat", "parseInt", "parseLong", "pow",
        "print", "printf", "println", "random", "remove", "replace", "round", "set",
        "sin", "size", "sleep", "split", "sqrt", "startsWith", "substring", "tan",
        "toLowerCase", "toString", "toUpperCase", "trim", "valueOf"
    ]

    static let csharpFunctions: [String] = [
        "Abs", "Add", "All", "Any", "Average", "Ceil", "Clear", "Concat", "Contains",
        "Count", "EndsWith", "Equals", "First", "Floor", "Format", "GetHashCode",
        "IndexOf", "IsNullOrEmpty", "IsNullOrWhiteSpace", "Join", "Log", "Max", "Min",
        "Parse", "Pow", "Read", "ReadLine", "Remove", "Replace", "Reverse", "Round",
        "Select", "Single", "Sort", "Split", "StartsWith", "Substring", "Sum", "ToArray",
        "ToList", "ToLower", "ToString", "ToUpper", "Trim", "TryParse", "Where", "Write",
        "WriteLine"
    ]

    static let goFunctions: [String] = [
        "append", "cap", "clear", "close", "complex", "copy", "delete", "Errorf", "Exit",
        "Fprint", "Fprintf", "Fprintln", "Fatal", "Fatalf", "Getenv", "imag", "Itoa",
        "len", "LookupEnv", "make", "max", "min", "new", "Now", "panic", "ParseFloat",
        "ParseInt", "print", "Print", "Printf", "println", "Println", "real", "recover",
        "Sprint", "Sprintf", "Sscanf"
    ]

    static let rustFunctions: [String] = [
        "assert", "assert_eq", "assert_ne", "Box", "clone", "collect", "contains",
        "debug_assert", "debug_assert_eq", "dbg", "drop", "eprint", "eprintln",
        "enumerate", "Err", "expect", "filter", "fold", "format", "from", "get",
        "insert", "into", "into_iter", "iter", "len", "map", "new", "None", "ok",
        "Ok", "Option", "panic", "pop", "print", "println", "push", "remove", "Result",
        "Some", "String", "to_string", "todo", "unimplemented", "unreachable", "unwrap",
        "vec", "Vec"
    ]

    static let rubyFunctions: [String] = [
        "attr_accessor", "attr_reader", "attr_writer", "block_given", "chomp", "clone",
        "count", "delete", "downto", "dup", "each", "extend", "format", "freeze",
        "gets", "include", "instance_of", "is_a", "kind_of", "lambda", "length", "loop",
        "map", "module_function", "open", "p", "prepend", "print", "proc", "puts",
        "raise", "rand", "readline", "readlines", "reject", "require", "require_relative",
        "respond_to", "select", "size", "sprintf", "step", "tap", "times", "to_a", "to_f",
        "to_h", "to_i", "to_s", "upto"
    ]

    static let phpFunctions: [String] = [
        "abs", "array_keys", "array_merge", "array_pop", "array_push", "array_sum",
        "array_values", "count", "date", "die", "exit", "explode", "fclose", "fgets",
        "file_get_contents", "file_put_contents", "floatval", "floor", "fopen", "fprintf",
        "fread", "fwrite", "header", "htmlentities", "htmlspecialchars", "implode",
        "in_array", "intval", "is_array", "is_int", "is_null", "is_string", "json_decode",
        "json_encode", "lcfirst", "ltrim", "max", "mb_strlen", "mb_strtolower",
        "mb_strtoupper", "mb_substr", "min", "mktime", "mt_rand", "number_format", "pow",
        "preg_match", "preg_replace", "print", "printf", "print_r", "rand", "round",
        "rtrim", "serialize", "sort", "sprintf", "sqrt", "str_replace", "str_repeat",
        "str_split", "strchr", "strcmp", "strlen", "strtolower", "strpos", "strrpos",
        "strstr", "strtoupper", "strtotime", "substr", "time", "trim", "ucfirst",
        "ucwords", "unserialize", "var_dump"
    ]

    static let sqlFunctions: [String] = [
        "ABS", "AVG", "CAST", "CEIL", "COALESCE", "CONCAT", "CONVERT", "COS", "COUNT",
        "CURRENT_DATE", "CURRENT_TIMESTAMP", "CURRENT_USER", "CURDATE", "DATE", "DAY",
        "EXP", "EXTRACT", "FLOOR", "GREATEST", "HOUR", "INITCAP", "LEAST", "LEFT", "LEN",
        "LENGTH", "LOG", "LOWER", "LTRIM", "MAX", "MIN", "MINUTE", "MOD", "MONTH", "NOW",
        "NULLIF", "POWER", "RANDOM", "REPLACE", "RIGHT", "ROUND", "RTRIM", "SECOND",
        "SIGN", "SIN", "SQRT", "SUBSTRING", "SUBSTR", "SUM", "TAN", "TIME", "TIMESTAMP",
        "TRIM", "UPPER", "USER", "YEAR"
    ]
}
