import Foundation

extension CompletionDefinitions {

// MARK: - Signature table contents

    static let swiftSignatures: [String: [FunctionSignature]] = [
        "print": [
            FunctionSignature(name: "print",
                              parameters: ["_ items: Any..."],
                              description: "Writes the textual representation of the items to standard output."),
            FunctionSignature(name: "print",
                              parameters: ["_ items: Any...",
                                           "separator: String = \" \"",
                                           "terminator: String = \"\\n\""],
                              description: "Writes the items with the given separator and terminator.")
        ],
        "abs": [
            FunctionSignature(name: "abs",
                              returnType: "T",
                              parameters: ["_ x: T"],
                              description: "Returns the absolute value of x.")
        ],
        "map": [
            FunctionSignature(name: "map",
                              returnType: "[T]",
                              parameters: ["_ transform: (Element) throws -> T"],
                              description: "Returns an array containing the results of mapping transform "
                                + "over the sequence.")
        ],
        "max": [
            FunctionSignature(name: "max",
                              returnType: "T?",
                              parameters: [],
                              description: "Returns the maximum element in the sequence."),
            FunctionSignature(name: "max",
                              returnType: "T",
                              parameters: ["_ x: T", "_ y: T"],
                              description: "Returns the greater of two comparable values.")
        ],
        "min": [
            FunctionSignature(name: "min",
                              returnType: "T?",
                              parameters: [],
                              description: "Returns the minimum element in the sequence."),
            FunctionSignature(name: "min",
                              returnType: "T",
                              parameters: ["_ x: T", "_ y: T"],
                              description: "Returns the lesser of two comparable values.")
        ]
    ]

    static let pythonSignatures: [String: [FunctionSignature]] = [
        "print": [
            FunctionSignature(name: "print",
                              parameters: ["*objects", "sep=' '", "end='\\n'"],
                              description: "Prints objects to the text stream.")
        ],
        "len": [
            FunctionSignature(name: "len",
                              returnType: "int",
                              parameters: ["obj"],
                              description: "Return the number of items in a container.")
        ],
        "range": [
            FunctionSignature(name: "range",
                              returnType: "range",
                              parameters: ["stop"],
                              description: "Return an immutable sequence of integers."),
            FunctionSignature(name: "range",
                              returnType: "range",
                              parameters: ["start", "stop", "step"],
                              description: "Return an immutable sequence of integers.")
        ],
        "abs": [
            FunctionSignature(name: "abs",
                              parameters: ["x"],
                              description: "Return the absolute value of a number.")
        ],
        "open": [
            FunctionSignature(name: "open",
                              returnType: "TextIOWrapper",
                              parameters: ["file", "mode='r'", "encoding=None"],
                              description: "Open a file and return a corresponding file object.")
        ],
        "enumerate": [
            FunctionSignature(name: "enumerate",
                              returnType: "enumerate",
                              parameters: ["iterable", "start=0"],
                              description: "Return an enumerate object yielding index and value pairs.")
        ]
    ]

    static let javascriptSignatures: [String: [FunctionSignature]] = [
        "parseInt": [
            FunctionSignature(name: "parseInt",
                              returnType: "number",
                              parameters: ["string", "radix"],
                              description: "Parses a string argument and returns an integer.")
        ],
        "parseFloat": [
            FunctionSignature(name: "parseFloat",
                              returnType: "number",
                              parameters: ["string"],
                              description: "Parses a string argument and returns a floating point number.")
        ],
        "setTimeout": [
            FunctionSignature(name: "setTimeout",
                              returnType: "number",
                              parameters: ["callback", "delay", "...args"],
                              description: "Calls a function after a delay in milliseconds.")
        ],
        "fetch": [
            FunctionSignature(name: "fetch",
                              returnType: "Promise<Response>",
                              parameters: ["input", "init"],
                              description: "Fetches a resource from the network.")
        ],
        "log": [
            FunctionSignature(name: "log",
                              parameters: ["...data"],
                              description: "Outputs a message to the console.")
        ]
    ]

    static let cSignatures: [String: [FunctionSignature]] = [
        "printf": [
            FunctionSignature(name: "printf",
                              returnType: "int",
                              parameters: ["format", "..."],
                              description: "Prints formatted output to standard output.")
        ],
        "strlen": [
            FunctionSignature(name: "strlen",
                              returnType: "size_t",
                              parameters: ["str"],
                              description: "Returns the length of a string.")
        ],
        "snprintf": [
            FunctionSignature(name: "snprintf",
                              returnType: "int",
                              parameters: ["str", "size", "format", "..."],
                              description: "Writes formatted output to a sized buffer.")
        ],
        "malloc": [
            FunctionSignature(name: "malloc",
                              returnType: "void *",
                              parameters: ["size"],
                              description: "Allocates size bytes of uninitialized memory.")
        ],
        "memcpy": [
            FunctionSignature(name: "memcpy",
                              returnType: "void *",
                              parameters: ["dest", "src", "n"],
                              description: "Copies n bytes from src to dest.")
        ]
    ]

    static let javaSignatures: [String: [FunctionSignature]] = [
        "println": [
            FunctionSignature(name: "println",
                              parameters: [],
                              description: "Prints a line terminator."),
            FunctionSignature(name: "println",
                              parameters: ["x"],
                              description: "Prints a value and then terminates the line.")
        ],
        "print": [
            FunctionSignature(name: "print",
                              parameters: ["x"],
                              description: "Prints a value without terminating the line.")
        ],
        "parseInt": [
            FunctionSignature(name: "parseInt",
                              returnType: "int",
                              parameters: ["s", "radix"],
                              description: "Parses a string as an integer in the given radix.")
        ],
        "length": [
            FunctionSignature(name: "length",
                              returnType: "int",
                              parameters: [],
                              description: "Returns the length of the sequence.")
        ],
        "substring": [
            FunctionSignature(name: "substring",
                              returnType: "String",
                              parameters: ["beginIndex"],
                              description: "Returns a substring from beginIndex to the end."),
            FunctionSignature(name: "substring",
                              returnType: "String",
                              parameters: ["beginIndex", "endIndex"],
                              description: "Returns a substring in the given range.")
        ],
        "format": [
            FunctionSignature(name: "format",
                              returnType: "String",
                              parameters: ["format", "args..."],
                              description: "Formats a string using a format string and arguments.")
        ]
    ]

    static let goSignatures: [String: [FunctionSignature]] = [
        "len": [
            FunctionSignature(name: "len",
                              returnType: "int",
                              parameters: ["v"],
                              description: "Returns the length of v.")
        ],
        "append": [
            FunctionSignature(name: "append",
                              returnType: "Slice",
                              parameters: ["slice", "elems..."],
                              description: "Appends elements to the end of a slice.")
        ],
        "make": [
            FunctionSignature(name: "make",
                              returnType: "Type",
                              parameters: ["type", "len", "cap"],
                              description: "Allocates and initializes a slice, map or channel.")
        ],
        "copy": [
            FunctionSignature(name: "copy",
                              returnType: "int",
                              parameters: ["dst", "src"],
                              description: "Copies elements from src into dst.")
        ],
        "Printf": [
            FunctionSignature(name: "Printf",
                              returnType: "(n int, err error)",
                              parameters: ["format", "a..."],
                              description: "Formats according to a format specifier and writes to standard output.")
        ]
    ]

    static let rustSignatures: [String: [FunctionSignature]] = [
        "println!": [
            FunctionSignature(name: "println!",
                              parameters: ["format: &str", "..."],
                              description: "Prints formatted text to stdout with a newline.")
        ],
        "format!": [
            FunctionSignature(name: "format!",
                              returnType: "String",
                              parameters: ["format: &str", "..."],
                              description: "Creates a String using interpolation of runtime expressions.")
        ],
        "vec!": [
            FunctionSignature(name: "vec!",
                              returnType: "Vec<T>",
                              parameters: ["elem: T; n: usize"],
                              description: "Creates a Vec containing n copies of elem.")
        ],
        "assert_eq!": [
            FunctionSignature(name: "assert_eq!",
                              parameters: ["left", "right"],
                              description: "Asserts that two expressions are equal to each other.")
        ],
        "len": [
            FunctionSignature(name: "len",
                              returnType: "usize",
                              parameters: [],
                              description: "Returns the number of elements in the collection.")
        ]
    ]

    static let sqlSignatures: [String: [FunctionSignature]] = [
        "count": [
            FunctionSignature(name: "COUNT",
                              parameters: ["expr"],
                              description: "Returns the number of rows matching the expression.")
        ],
        "coalesce": [
            FunctionSignature(name: "COALESCE",
                              parameters: ["a", "b", "..."],
                              description: "Returns the first non-null value in the list.")
        ],
        "sum": [
            FunctionSignature(name: "SUM",
                              parameters: ["expr"],
                              description: "Returns the sum of a numeric expression.")
        ],
        "avg": [
            FunctionSignature(name: "AVG",
                              parameters: ["expr"],
                              description: "Returns the average value of an expression.")
        ],
        "substring": [
            FunctionSignature(name: "SUBSTRING",
                              returnType: "string",
                              parameters: ["str", "start", "length"],
                              description: "Returns part of a string.")
        ],
        "concat": [
            FunctionSignature(name: "CONCAT",
                              parameters: ["a", "b", "..."],
                              description: "Concatenates two or more strings.")
        ]
    ]

    static let signatureTable: [Language: [String: [FunctionSignature]]] = [
        .swift: swiftSignatures,
        .python: pythonSignatures,
        .javascript: javascriptSignatures,
        .typescript: javascriptSignatures,
        .cLanguage: cSignatures,
        .java: javaSignatures,
        .goLanguage: goSignatures,
        .rust: rustSignatures,
        .sql: sqlSignatures
    ]

    static let functionTable: [Language: [String]] = [
        .swift: swiftFunctions,
        .python: pythonFunctions,
        .javascript: javascriptFunctions,
        .typescript: typescriptFunctions,
        .cLanguage: cFunctions,
        .cpp: cppFunctions,
        .java: javaFunctions,
        .csharp: csharpFunctions,
        .goLanguage: goFunctions,
        .rust: rustFunctions,
        .ruby: rubyFunctions,
        .php: phpFunctions,
        .sql: sqlFunctions
    ]
}
