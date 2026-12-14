// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.idef0.attribute.{AnyToAnyPersistent,
// ColorPersistent,DecompositionTypePersistent,FRectanglePersistent,FontPersistent,
// FunctionOunerPersistent,FunctionTypePersistent,IDEF0ModelPreferencesPersistent,ReaderPersistent,
// SectorBorderPersistent,SectorPersistent,SectorPointPersistent,SectorPropertiesPersistent,
// StatusPersistent,TextLabelPersistent,VisualDataPersisitent,DFDSName}.
//
// Table / field names and annotation ids are the Java ones (checked against
// data/persistent_fields.xml of Fixtures/*.rsf). Java class names are kept exactly, typos included
// (`FunctionOunerPersistent`, `VisualDataPersisitent`, `textHieght`, `textAligment`).

import Foundation
import RamusAttributes
import RamusCore

private let pkg = "com.ramussoft.idef0.attribute."

/// Java `AnyToAnyPersistent` (table `any_to_any_elements`, ONE_TO_ONE by annotation but a list per
/// element in practice): one "added row" of a stream (`otherElement`) with an optional status.
public final class AnyToAnyPersistent: AbstractPersistent {
    public var otherElement: Int = 0
    public var elementStatus: String?

    public required init() { super.init() }

    /// Java `AnyToAnyPersistent(long otheElement)`.
    public convenience init(otherElement: Int) {
        self.init()
        self.otherElement = otherElement
    }

    public override class var schema: PersistentSchema {
        .define(AnyToAnyPersistent.self, javaClass: pkg + "AnyToAnyPersistent", table: "any_to_any_elements", fields: [
            .long("otherElement", id: 2, \.otherElement, primary: true),
            .text("elementStatus", id: 3, \.elementStatus),
        ])
    }
}

/// Java `ColorPersistent` (table `colors`): `color` = `java.awt.Color.getRGB()`.
public final class ColorPersistent: AbstractPersistent {
    public var color: Int = 0

    public override class var schema: PersistentSchema {
        .define(ColorPersistent.self, javaClass: pkg + "ColorPersistent", table: "colors", fields: [
            .integer("color", id: 2, \.color),
        ])
    }
}

/// Java `DecompositionTypePersistent` (table `decomposition_types`).
public final class DecompositionTypePersistent: AbstractPersistent {
    public var type: Int = 0

    public override class var schema: PersistentSchema {
        .define(DecompositionTypePersistent.self, javaClass: pkg + "DecompositionTypePersistent",
                table: "decomposition_types", fields: [
                    .integer("type", id: 2, \.type),
                ])
    }
}

/// Java `FRectanglePersistent` (table `rectangles`).
public final class FRectanglePersistent: AbstractPersistent {
    public var x: Double = 0
    public var y: Double = 0
    public var width: Double = 0
    public var height: Double = 0

    public override class var schema: PersistentSchema {
        .define(FRectanglePersistent.self, javaClass: pkg + "FRectanglePersistent", table: "rectangles", fields: [
            .double("x", id: 2, \.x),
            .double("y", id: 3, \.y),
            .double("width", id: 4, \.width),
            .double("height", id: 5, \.height),
        ])
    }
}

/// Java `FontPersistent` (table `fonts`).
public final class FontPersistent: AbstractPersistent {
    public var name: String?
    public var style: Int = 0
    public var size: Int = 0

    public override class var schema: PersistentSchema {
        .define(FontPersistent.self, javaClass: pkg + "FontPersistent", table: "fonts", fields: [
            .text("name", id: 2, \.name),
            .integer("style", id: 3, \.style),
            .integer("size", id: 4, \.size),
        ])
    }
}

/// Java `FunctionOunerPersistent` (sic; table `function_ouners`).
public final class FunctionOunerPersistent: AbstractPersistent {
    public var ounerId: Int = 0

    public override class var schema: PersistentSchema {
        .define(FunctionOunerPersistent.self, javaClass: pkg + "FunctionOunerPersistent", table: "function_ouners", fields: [
            .long("ounerId", id: 2, \.ounerId),
        ])
    }
}

/// Java `FunctionTypePersistent` (table `function_types`).
public final class FunctionTypePersistent: AbstractPersistent {
    public var type: Int = 0

    public override class var schema: PersistentSchema {
        .define(FunctionTypePersistent.self, javaClass: pkg + "FunctionTypePersistent", table: "function_types", fields: [
            .integer("type", id: 2, \.type),
        ])
    }
}

/// Java `IDEF0ModelPreferencesPersistent` (table `model_preferences`).
public final class IDEF0ModelPreferencesPersistent: AbstractPersistent {
    public var projectName: String? = ""
    public var projectAutor: String? = ""
    public var definition: String? = ""
    public var createDate: Date? = Date()
    public var changeDate: Date? = Date()
    public var usedAt: String? = ""
    public var modelLetter: String?
    public var diagramSize: String? = "A4"
    public var termAttribute: Int?

    public override class var schema: PersistentSchema {
        .define(IDEF0ModelPreferencesPersistent.self, javaClass: pkg + "IDEF0ModelPreferencesPersistent",
                table: "model_preferences", fields: [
                    .text("projectName", id: 2, \.projectName),
                    .text("projectAutor", id: 3, \.projectAutor),
                    .text("definition", id: 4, \.definition),
                    .date("createDate", id: 5, \.createDate),
                    .date("changeDate", id: 6, \.changeDate),
                    .text("usedAt", id: 7, \.usedAt),
                    .text("modelLetter", id: 8, \.modelLetter),
                    .text("diagramSize", id: 9, \.diagramSize),
                    .long("termAttribute", id: 10, \.termAttribute),
                ])
    }
}

/// Java `ReaderPersistent` (table `readers`): one "reader" (reviewer) entry of the model frame.
public final class ReaderPersistent: AbstractPersistent {
    public var date: Date? = Date()
    public var reader: String? = ""

    public override class var schema: PersistentSchema {
        .define(ReaderPersistent.self, javaClass: pkg + "ReaderPersistent", table: "readers", fields: [
            .date("date", id: 2, \.date, primary: true),
            .text("reader", id: 3, \.reader, primary: true),
        ])
    }
}

/// Java `SectorBorderPersistent` (table `sector_borders`): one end of an arrow segment.
///
/// * `functionType` — side of the bound box (`IDEF0Side`), -1 if none;
/// * `borderType` — side of the diagram frame the end lies on, -1 if none;
/// * `function` — element id of the bound box (-1 none); `crosspoint` — crosspoint id (-1 none);
/// * `tunnelSoft` — `Crosspoint.TUNNEL_*` style for a tunnel at this end.
public final class SectorBorderPersistent: AbstractPersistent {
    public var functionType: Int = -1
    public var borderType: Int = -1
    public var function: Int = -1
    public var crosspoint: Int = -1
    public var tunnelSoft: Int = 0

    public override class var schema: PersistentSchema {
        .define(SectorBorderPersistent.self, javaClass: pkg + "SectorBorderPersistent", table: "sector_borders", fields: [
            .integer("functionType", id: 2, \.functionType),
            .integer("borderType", id: 3, \.borderType),
            .long("function", id: 4, \.function),
            .long("crosspoint", id: 5, \.crosspoint),
            .integer("tunnelSoft", id: 6, \.tunnelSoft),
        ])
    }
}

/// Java `SectorPersistent` (table `sectors`): per-arrow-segment state (creation state, label
/// visibility / alternative text, legacy binary visual attributes and the newer explicit
/// stroke / font / colour fields).
public final class SectorPersistent: AbstractPersistent {
    public var createState: Int = 0
    public var createPos: Double = -1
    /// Deprecated binary stroke+font+colour blob (`DataSaver` encoding).
    public var visualAttributes: Data? = Data()
    public var showText: Int = 1
    public var alternativeText: String? = ""
    public var textAligment: Int = 0
    public var strokeKind: String?
    public var strokeWidth: Double?
    public var strokeEndCap: Int?
    public var strokeLineJoin: Int?
    public var strokeDashPhase: Double?
    public var strokeMiterLimit: Double?
    public var strokeDash: String?
    public var strokeType: Int?
    public var fontName: String?
    public var fontStyle: Int?
    public var fontSize: Int?
    public var color: Int?

    public override class var schema: PersistentSchema {
        .define(SectorPersistent.self, javaClass: pkg + "SectorPersistent", table: "sectors", fields: [
            .integer("createState", id: 2, \.createState),
            .double("createPos", id: 3, \.createPos),
            .binary("visualAttributes", id: 4, \.visualAttributes),
            .integer("showText", id: 5, \.showText),
            .text("alternativeText", id: 6, \.alternativeText),
            .integer("textAligment", id: 7, \.textAligment),
            .text("strokeKind", id: 8, \.strokeKind),
            .double("strokeWidth", id: 9, \.strokeWidth),
            .integer("strokeEndCap", id: 10, \.strokeEndCap),
            .integer("strokeLineJoin", id: 11, \.strokeLineJoin),
            .double("strokeDashPhase", id: 12, \.strokeDashPhase),
            .double("strokeMiterLimit", id: 13, \.strokeMiterLimit),
            .text("strokeDash", id: 14, \.strokeDash),
            .integer("strokeType", id: 15, \.strokeType),
            .text("fontName", id: 16, \.fontName),
            .integer("fontStyle", id: 17, \.fontStyle),
            .integer("fontSize", id: 18, \.fontSize),
            .integer("color", id: 19, \.color),
        ])
    }

    /// Java `getVisualAttributes()` never returned null in practice.
    public var visualAttributesData: Data { visualAttributes ?? Data() }
}

/// Java `SectorPointPersistent` (table `sector_points`, list per sector ordered by `position`).
/// Points sharing an ordinate id share the same x (or y) line in the editor.
public final class SectorPointPersistent: AbstractPersistent, Comparable {
    public var xOrdinateId: Int = 0
    public var yOrdinateId: Int = 0
    public var xPosition: Double = 0
    public var yPosition: Double = 0
    /// Java `getPointType()`: `Ordinate.TYPE_X/TYPE_Y` or -1.
    public var pointType: Int = 0
    public var position: Int = 0

    public override class var schema: PersistentSchema {
        .define(SectorPointPersistent.self, javaClass: pkg + "SectorPointPersistent", table: "sector_points", fields: [
            .long("xOrdinateId", id: 2, \.xOrdinateId, primary: true),
            .long("yOrdinateId", id: 3, \.yOrdinateId, primary: true),
            .double("xPosition", id: 4, \.xPosition),
            .double("yPosition", id: 5, \.yPosition),
            .integer("pointType", id: 6, \.pointType),
            .integer("position", id: 7, \.position),
        ])
    }

    public static func < (a: SectorPointPersistent, b: SectorPointPersistent) -> Bool { a.position < b.position }
    public static func == (a: SectorPointPersistent, b: SectorPointPersistent) -> Bool { a === b }
}

/// Java `SectorPropertiesPersistent` (table `sector_properties`): label/tilde state of an arrow.
public final class SectorPropertiesPersistent: AbstractPersistent {
    public var showTilda: Int = 0
    public var transparent: Int = 0
    public var tildaPos: Double = 0
    public var textX: Double = 0
    public var textY: Double = 0
    public var textWidth: Double = 0
    public var textHieght: Double = 0
    public var showText: Int = 0

    public override class var schema: PersistentSchema {
        .define(SectorPropertiesPersistent.self, javaClass: pkg + "SectorPropertiesPersistent",
                table: "sector_properties", fields: [
                    .integer("showTilda", id: 2, \.showTilda),
                    .integer("transparent", id: 3, \.transparent),
                    .double("tildaPos", id: 4, \.tildaPos),
                    .double("textX", id: 5, \.textX),
                    .double("textY", id: 6, \.textY),
                    .double("textWidth", id: 7, \.textWidth),
                    .double("textHieght", id: 8, \.textHieght),
                    .integer("showText", id: 9, \.showText),
                ])
    }
}

/// Java `StatusPersistent` (table `statuses`).
public final class StatusPersistent: AbstractPersistent {
    public var type: Int = 0
    public var otherName: String?

    public override class var schema: PersistentSchema {
        .define(StatusPersistent.self, javaClass: pkg + "StatusPersistent", table: "statuses", fields: [
            .integer("type", id: 2, \.type),
            .text("otherName", id: 3, \.otherName),
        ])
    }
}

/// Java `TextLabelPersistent` (table `text_labels`, ONE_TO_MANY): a free text on a diagram.
public final class TextLabelPersistent: AbstractPersistent, Comparable {
    public var position: Int = 0
    public var text: String? = ""
    public var x: Double = 0
    public var y: Double = 0
    public var width: Double = 0
    public var height: Double = 0
    public var fontName: String?
    public var fontStyle: Int = 0
    public var fontSize: Int = 0
    public var color: Int?

    public override class var schema: PersistentSchema {
        .define(TextLabelPersistent.self, javaClass: pkg + "TextLabelPersistent", table: "text_labels",
                type: .oneToMany, fields: [
                    .integer("position", id: 2, \.position, primary: true),
                    .text("text", id: 3, \.text),
                    .double("x", id: 4, \.x),
                    .double("y", id: 5, \.y),
                    .double("width", id: 6, \.width),
                    .double("height", id: 7, \.height),
                    .text("fontName", id: 8, \.fontName),
                    .integer("fontStyle", id: 9, \.fontStyle),
                    .integer("fontSize", id: 10, \.fontSize),
                    .integer("color", id: 11, \.color),
                ])
    }

    public static func < (a: TextLabelPersistent, b: TextLabelPersistent) -> Bool { a.position < b.position }
    public static func == (a: TextLabelPersistent, b: TextLabelPersistent) -> Bool { a === b }

    /// Bounds as a value type.
    public var bounds: FRectangle { FRectangle(x, y, width, height) }
    /// Java `new Font(fontName, fontStyle, fontSize)`.
    public var font: FontSpec { FontSpec(name: fontName ?? "Dialog", style: fontStyle, size: fontSize) }
    /// Java `new Color(color, true)` if set.
    public var rgba: RGBA? { color.map { RGBA(argb: $0) } }
}

/// Java `VisualDataPersisitent` (sic; table `visual_datas`): the per-function "sector data" blob.
public final class VisualDataPersisitent: AbstractPersistent {
    public var data: Data?

    public override class var schema: PersistentSchema {
        .define(VisualDataPersisitent.self, javaClass: pkg + "VisualDataPersisitent", table: "visual_datas", fields: [
            .binary("data", id: 2, \.data),
        ])
    }
}

/// Java `DFDSName` (table `dfds_names`): the two-part name of a DFDS function. `shortNameSource`
/// / `longNameSource` are editing sources (not persisted) compiled by `compileDFDSName`.
public final class DFDSName: AbstractPersistent, Comparable {
    public var shortName: String?
    public var longName: String?
    public var shortNameSource: String?
    public var longNameSource: String?

    public override class var schema: PersistentSchema {
        .define(DFDSName.self, javaClass: pkg + "DFDSName", table: "dfds_names", fields: [
            .text("shortName", id: 2, \.shortName),
            .text("longName", id: 3, \.longName),
        ])
    }

    /// Java `toString()`: the short name ("" if nil).
    public override var description: String { shortName ?? "" }

    public static func == (a: DFDSName, b: DFDSName) -> Bool {
        a.shortName == b.shortName && a.longName == b.longName
    }

    public static func < (a: DFDSName, b: DFDSName) -> Bool {
        StringCollator.compare(a.description, b.description) < 0
    }
}
