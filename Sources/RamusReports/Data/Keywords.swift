// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.report.xml.Keywords and com.dsoft.pb.idef.report.Keywords.
//
// Java built a reverse map (localised value -> key) from every language of a resource bundle,
// later bundles overriding earlier ones. The tables below are exactly the entries of those
// maps whose key is a report keyword (generated with the Java Properties loader).

import Foundation

/// Report keywords: localised connection / virtual attribute names.
public struct ReportKeywords: Sendable {
    /// Localised name -> keyword.
    public let table: [String: String]
    /// Java `XMLReportEngine.KEYWORDS.hasName` trims the value; the IDEF0 one does not.
    let trimsValue: Bool

    /// Java `hasName(value, connectionName)`: is `connectionName` a localised form of `value`?
    public func hasName(_ value: String, _ connectionName: String) -> Bool {
        guard let key = table[connectionName] else { return false }
        return key == (trimsValue ? value.trimmingCharacters(in: .whitespacesAndNewlines) : value)
    }

    /// Java `getValues(key)`: every localised name of a keyword.
    public func values(for key: String) -> [String] {
        table.filter { $0.value == key }.map(\.key).sorted()
    }

    /// `com.ramussoft.report.xml.Keywords` (virtual row attributes, bundle `reportgui`).
    public static let report = ReportKeywords(table: [
        "CatalogName": "QualifierName",
        "QualifierName": "QualifierName", // older English name, accepted for compatibility
        "Code": "Code",
        "CodeIDEF0": "CodeIDEF0",
        "Name": "Name",
        "SerialNumber": "SerialNumber",
        "Код": "Code",
        "КодIDEF0": "CodeIDEF0",
        "НПП": "SerialNumber",
        "Назва": "Name",
        "НазваКласифікатора": "QualifierName",
        "Название": "Name",
        "НазваниеКлассификатора": "QualifierName",
    ], trimsValue: true)

    /// `com.dsoft.pb.idef.report.Keywords` (IDEF0 connections, bundle `com/ramussoft/idef0/print`).
    public static let idef0 = ReportKeywords(table: [
        "AllControls": "AllControls",
        "AllInputs": "AllInputs",
        "AllInputsControls": "AllInputsControls",
        "AllInputsControlsMechanisms": "AllInputsControlsMechanisms",
        "AllInputsMechanisms": "AllInputsMechanisms",
        "AllMechanisms": "AllMechanisms",
        "AllOutputs": "AllOutputs",
        "Catalogs": "Qualifiers",
        // Name used by older English versions (e.g. Fixtures/Enterprise activity.rsf);
        // not a keyword of the last Java release. Accepted for compatibility.
        "Qualifiers": "Qualifiers",
        "Controls": "Controls",
        "Inputs": "Inputs",
        "InputsControls": "InputsControls",
        "InputsControlsMechanisms": "InputsControlsMechanisms",
        "InputsMechanisms": "InputsMechanisms",
        "Mechanisms": "Mechanisms",
        "Name": "Name",
        "Outputs": "Outputs",
        "Owners": "Owners",
        "Roles": "Roles",
        "Streams": "Streams",
        "Text": "Text",
        "Виходи": "Outputs",
        "Власники": "Owners",
        "ВсеВходы": "AllInputs",
        "ВсеВходыМеханизмы": "AllInputsMechanisms",
        "ВсеВходыУправление": "AllInputsControls",
        "ВсеВходыУправлениеМеханизмы": "AllInputsControlsMechanisms",
        "ВсеВыходы": "AllOutputs",
        "ВсеМеханизмы": "AllMechanisms",
        "ВсеУправление": "AllControls",
        "ВсіВиходи": "AllOutputs",
        "ВсіВходи": "AllInputs",
        "ВсіВходиМеханізми": "AllInputsMechanisms",
        "ВсіВходиУправління": "AllInputsControls",
        "ВсіВходиУправлінняМеханізми": "AllInputsControlsMechanisms",
        "ВсіМеханізми": "AllMechanisms",
        "ВсіУправління": "AllControls",
        "Входи": "Inputs",
        "ВходиМеханізми": "InputsMechanisms",
        "ВходиУправління": "InputsControls",
        "ВходиУправлінняМеханізми": "InputsControlsMechanisms",
        "Входы": "Inputs",
        "ВходыМеханизмы": "InputsMechanisms",
        "ВходыУправление": "InputsControls",
        "ВходыУправлениеМеханизмы": "InputsControlsMechanisms",
        "Выходы": "Outputs",
        "Класифікатори": "Qualifiers",
        "Классификаторы": "Qualifiers",
        "Механизмы": "Mechanisms",
        "Механізми": "Mechanisms",
        "Назва": "Name",
        "Название": "Name",
        "Потоки": "Streams",
        "Роли": "Roles",
        "Ролі": "Roles",
        "Собственники": "Owners",
        "Текст": "Text",
        "Управление": "Controls",
        "Управління": "Controls",
    ], trimsValue: false)
}
