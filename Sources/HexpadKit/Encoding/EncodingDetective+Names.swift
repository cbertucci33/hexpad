import Foundation

// MARK: - Encoding name tables

extension EncodingDetective {

    /// Get encoding name from string encoding value
    public static func encodingName(from nsEncoding: UInt) -> String {
        encodingNamesByRawValue[nsEncoding] ?? "UTF-8"
    }

    /// Get UInt from encoding name
    ///
    /// Normalizes the input by stripping dashes and uppercasing so both spellings
    /// resolve ("UTF-16-LE" and "UTF-16LE"). Every string that encodingName(from:) can
    /// emit must round-trip back to the same UInt here.
    public static func nsEncoding(from name: String) -> UInt {
        rawValuesByNormalizedName[normalizedName(name)] ?? String.Encoding.utf8.rawValue
    }

    /// One spelling for the encoding names callers pass in: strips dashes,
    /// underscores and spaces, then uppercases. "UTF-16-LE" and "UTF-16LE"
    /// both resolve to "UTF16LE".
    static func normalizedName(_ name: String) -> String {
        name.uppercased()
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: " ", with: "")
    }

    /// Every name `encodingName(from:)` can report, keyed by raw value.
    private static let encodingNamesByRawValue: [UInt: String] = [
        String.Encoding.utf8.rawValue: "UTF-8",
        String.Encoding.utf16.rawValue: "UTF-16",
        String.Encoding.utf16BigEndian.rawValue: "UTF-16-BE",
        String.Encoding.utf16LittleEndian.rawValue: "UTF-16-LE",
        String.Encoding.utf32BigEndian.rawValue: "UTF-32-BE",
        String.Encoding.utf32LittleEndian.rawValue: "UTF-32-LE",
        String.Encoding.ascii.rawValue: "ASCII",
        String.Encoding.isoLatin1.rawValue: "ISO-8859-1",
        String.Encoding.isoLatin2.rawValue: "ISO-8859-2",
        String.Encoding.windowsCP1252.rawValue: "Windows-1252",
        String.Encoding.windowsCP1251.rawValue: "Windows-1251",
        String.Encoding.windowsCP1254.rawValue: "Windows-1254",
        String.Encoding.shiftJIS.rawValue: "Shift_JIS",
        String.Encoding.japaneseEUC.rawValue: "EUC-JP",
        String.Encoding.iso2022JP.rawValue: "ISO-2022-JP",
        String.Encoding.macOSRoman.rawValue: "MacRoman",
        String.Encoding.nonLossyASCII.rawValue: "Non-Lossy ASCII",
        2147484175: "ISO 8859-15",
        2147484173: "ISO 8859-13",
        2147484672: "OEM 437",
        2147484688: "OEM 850",
        2147484693: "OEM 860",
        2147484694: "OEM 861",
        2147484695: "OEM 862",
        2147484696: "OEM 863",
        2147484698: "OEM 865",
        String.Encoding.windowsCP1250.rawValue: "Windows-1250",
        2147484690: "OEM 852",
        2147484164: "ISO 8859-4",
        2147484678: "OEM 775",
        2147484935: "Windows-1257",
        2147484165: "ISO 8859-5",
        2147486210: "KOI8-R",
        2147486216: "KOI8-U",
        2147484691: "OEM 855",
        2147484699: "OEM 866",
        2147484167: "ISO 8859-7",
        2147484677: "OEM 737",
        2147484700: "OEM 869",
        String.Encoding.windowsCP1253.rawValue: "Windows-1253",
        2147484169: "ISO 8859-9",
        2147484163: "ISO 8859-3",
        2147484692: "OEM 857",
        2147484168: "ISO 8859-8",
        2147484933: "Windows-1255",
        2147484166: "ISO 8859-6",
        2147484934: "Windows-1256",
        2147484936: "Windows-1258",
        2147484701: "TIS-620",
        2147486209: "Shift-JIS X0213",
        2147484706: "Windows 949",
        2147486016: "EUC-KR",
        2147486211: "Big5",
        2147486000: "GB2312",
        2147484705: "GBK",
        2147485234: "GB18030"
    ]

    /// Every raw value `nsEncoding(from:)` resolves, keyed by normalized name.
    private static let rawValuesByNormalizedName: [String: UInt] = [
        "UTF8": String.Encoding.utf8.rawValue,
        "UTF16": String.Encoding.utf16.rawValue,
        "UTF16LE": String.Encoding.utf16LittleEndian.rawValue,
        "UTF16BE": String.Encoding.utf16BigEndian.rawValue,
        "UTF32LE": String.Encoding.utf32LittleEndian.rawValue,
        "UTF32BE": String.Encoding.utf32BigEndian.rawValue,
        "ASCII": String.Encoding.ascii.rawValue,
        "ISO88591": String.Encoding.isoLatin1.rawValue,
        "ISO88592": String.Encoding.isoLatin2.rawValue,
        "WINDOWS1252": String.Encoding.windowsCP1252.rawValue,
        "WINDOWS1251": String.Encoding.windowsCP1251.rawValue,
        "WINDOWS1254": String.Encoding.windowsCP1254.rawValue,
        "SHIFTJIS": String.Encoding.shiftJIS.rawValue,
        "EUCJP": String.Encoding.japaneseEUC.rawValue,
        "ISO2022JP": String.Encoding.iso2022JP.rawValue,
        "MACROMAN": String.Encoding.macOSRoman.rawValue,
        "NONLOSSYASCII": String.Encoding.nonLossyASCII.rawValue,
        "ISO885915": 2147484175,
        "OEM437": 2147484672,
        "OEM850": 2147484688,
        "OEM860": 2147484693,
        "OEM861": 2147484694,
        "OEM862": 2147484695,
        "OEM863": 2147484696,
        "OEM865": 2147484698,
        "WINDOWS1250": String.Encoding.windowsCP1250.rawValue,
        "OEM852": 2147484690,
        "ISO88594": 2147484164,
        "ISO885913": 2147484173,
        "OEM775": 2147484678,
        "WINDOWS1257": 2147484935,
        "ISO88595": 2147484165,
        "KOI8R": 2147486210,
        "KOI8U": 2147486216,
        "OEM855": 2147484691,
        "OEM866": 2147484699,
        "ISO88597": 2147484167,
        "OEM737": 2147484677,
        "OEM869": 2147484700,
        "WINDOWS1253": String.Encoding.windowsCP1253.rawValue,
        "ISO88599": 2147484169,
        "ISO88593": 2147484163,
        "OEM857": 2147484692,
        "ISO88598": 2147484168,
        "WINDOWS1255": 2147484933,
        "ISO88596": 2147484166,
        "WINDOWS1256": 2147484934,
        "WINDOWS1258": 2147484936,
        "TIS620": 2147484701,
        "SHIFTJISX0213": 2147486209,
        "WINDOWS949": 2147484706,
        "EUCKR": 2147486016,
        "BIG5": 2147486211,
        "GB2312": 2147486000,
        "GBK": 2147484705,
        "GB18030": 2147485234
    ]
}
