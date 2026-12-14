# RamusCore API guide (phase A)

RamusCore is the Swift port of Java `common` (`com.ramussoft.common.*`) plus the few `core`
types other modules use (`IEngineImpl`, `FileIEngineImpl`, `PersistentFactory`,
`IntegrityAccessorSuit`). Ported from Ramus by Vitaliy Yakovchuk, GPL-3.0; keep the
header comment in every file you port.

## 1. Java -> Swift conventions

| Java | Swift |
|---|---|
| `long`, `int`, ids | `Int` (64-bit). No `Int64` in public APIs. |
| `byte[]` | `Data` |
| `Object` attribute value | `Any?` |
| `List<Persistent>[]` | `[[Persistent]]` (one list per table) |
| `Hashtable<Element, X>` | `[Element: X]` |
| `Properties` | `[String: String]` |
| `getX()` / `isX()` | `x()` method (engine queries) or `x` / `isX` property (model objects) |
| `getX(long id)` | `x(withId:)`; by name: `x(named:)` |
| returns `null` | returns optional |
| `init(...)` plugin method | `initialize(engine:accessRules:)` |
| listener interface + `XAdapter` | `XListener` protocol (all methods have empty defaults) + `XAdapter` open class taking closures |
| `(Journaled) engine` | `engine.journaled` / `engine as? Journaled` |
| `(SomeIface) engine` (functional interface) | `engine.functionalInterface(SomeIface.self)` |
| `ServiceLoader` | `PluginRegistry.register(provider)` / `ServiceRegistry.register(x, as: P.self)` |
| `RuntimeException` on misuse | `precondition` (trap). Checked exceptions -> `throws` |
| `event.Event` / `logger.Event` | `EngineEvent` / `LogEvent` |

Selected engine renames (every protocol member's doc comment names its Java method):

| Java (`IEngine` / `Engine`) | Swift |
|---|---|
| `getQualifier(id)`, `getQualifiers()`, `getSystemQualifier(name)`, `getQualifierByName` | `qualifier(withId:)`, `qualifiers()`, `systemQualifier(named:)`, `qualifier(named:)` |
| `createAttribute(type)`, `createAttribute(id, type)`, `getAttributeByName` | `createAttribute(_:)`, `createAttribute(id:type:)`, `attribute(named:)` |
| `createElement(qId)`, `getElements(qId)`, `getElement(id)`, `getElement(name, qId)` | `createElement(qualifierId:)`, `elements(qualifierId:)`, `element(withId:)`, `element(named:qualifierId:)` |
| `getElements(Qualifier, List<Attribute>)` | `elements(qualifier:attributes:) -> [Element: [Any?]]` |
| `getAttribute(Element, Attribute)` / `setAttribute(e, a, v)` | `attributeValue(element:attribute:)` / `setAttributeValue(element:attribute:value:)` |
| `getBinaryAttribute`, `setBinaryAttribute` | `binaryAttribute(elementId:attributeId:)`, `setBinaryAttribute(elementId:attributeId:transaction:)` |
| `getStream/setStream/deleteStream/getStreamNames` | `stream(path:)`, `setStream(path:data:)`, `deleteStream(path:)`, `streamNames()` |
| `getProperties/setProperties`, `getInputStream/getOutputStream` | `properties(path:)`, `setProperties(path:_:)`, `inputStream(path:)`, `outputStream(path:)` (call `close()`) |
| `nextValue(seq)`, `getActiveBranch()`, `getDeligate()` | `nextValue(sequence:)`, `activeBranch`, `delegate` |
| `addElementListener(q, l)` | `addElementListener(l, qualifier: q)` (`nil` = all qualifiers) |
| `getPluginProperty(p, k)` | `pluginProperty(pluginName:key:)` |

## 2. Model objects

* `Qualifier`, `Attribute`, `Element` are **classes** (mutable, shared, as in Java).
  Equality is Java's: `Unique ==` compares only `id` (even across classes!); `Element` also
  compares `qualifierId`. `Attribute` is `Comparable` by locale-aware name.
  `qualifier.createSaveCopy()`, `attribute.copy()`, `element.copy()` make detached copies.
* `AttributeType` is a struct; equal by `(pluginName, typeName)` only; `description` = `"Core.Text"`.
* Value structs: `CalculateInfo`, `DeleteStatus`, `DeleteStatusList` (`add(nil)` ignored,
  `canDelete`), `FindObject`. `Branch` is a class (tree).
* `Transaction` is a class (`save`, `update`, `oldUpdate`, `delete`, `removeBranchInfo`).

## 3. Ids, sequences, branches

* Ids are engine-assigned `Int`s, unique per kind; `-1` means "none"/"let the engine choose"
  (`createElement(qualifierId:elementId: -1)`); `elementId == -1` in value APIs means the
  attribute *property* (setting stored on the attribute itself, `element: nil`).
* `nextValue(sequence:)` returns monotonically increasing values of a named sequence and is
  journaled. Plugins list their sequence names in `Plugin.sequences` (saved to `sequences.xml`).
* Branches form a tree rooted at branch `0` (`rootBranch()`). Every persistent row carries
  `valueBranchId` = branch in which it was written; reads see the active branch and its
  ancestors. `createBranch(parent:reason:type:module:)` creates **and activates** a branch.
  Branch 0 can't be deleted.

## 4. Declaring a Persistent (no reflection)

A persistent class maps to one table. Java's `@Table` + annotated getters become one
`override class var schema` built from typed key paths. Worked example — Java
`com.ramussoft.core.attribute.simple.HierarchicalPersistent`:

```java
@Table(name = "hierarchicals", type = TableType.ONE_TO_MANY)
public class HierarchicalPersistent extends AbstractPersistent {
    @Long(id = 2) public long getPreviousElementId() ...
    @Long(id = 3) public long getParentElementId() ...
    @Long(id = 4) public Long getIconId() ...          // boxed -> optional
}
```

```swift
import RamusCore

public final class HierarchicalPersistent: AbstractPersistent {
    public var previousElementId: Int = 0
    public var parentElementId: Int = 0
    public var iconId: Int? = -1

    public override class var schema: PersistentSchema {
        .define(HierarchicalPersistent.self,
                javaClass: "com.ramussoft.core.attribute.simple.HierarchicalPersistent",
                table: "hierarchicals", type: .oneToMany, fields: [
                    .long("previousElementId", id: 2, \.previousElementId),
                    .long("parentElementId",   id: 3, \.parentElementId),
                    .long("iconId",            id: 4, \.iconId),
                ])
    }
}
```

Rules (checked by `schema.validationErrors` and `PersistentRegistry.register`, which traps):

1. `javaClass:` = the **original Java FQCN** (it's the key in `persistents.xml`).
2. `table:` = `@Table(name)` without prefix; `type:` = `@Table(type)` (default `.oneToOne`).
3. One `.kind("javaPropertyName", id: annotationId, \.swiftProperty)` per annotated getter.
   The string must be the Java property name (getter minus `get`, first letter lowercased);
   column name is derived (`parentElementId` -> `parent_element_id`). Order doesn't matter:
   like Java, fields are sorted by name and `valueBranchId` is appended automatically.
4. Kinds: `.element`, `.attribute` (both take `autoset:`/`primary:`), `.qualifier`, `.id`
   (always primary+autoset), `.long` (`defaultValue:` only if Java had `setDefaultValue=true`),
   `.integer`, `.double`, `.text`, `.date`, `.binary`. Java primitive -> non-optional Swift
   property; boxed/`String`/`Date`/`byte[]` -> optional (`String` may also be non-optional).
5. Don't redeclare inherited fields (`attributeId`, `elementId` come from `AbstractPersistent`).
6. Properties need defaults (or provide `required init()`); the class must be constructible
   with no arguments.

What you get: `p.record()` / `T(record:)` (column values keyed by Java property name),
`p.copy()`, `p.value(forField:)`, `p.setValue(_:forField:)`, `hasSamePrimaryKey(as:)`,
`hasSameFieldValues(as:)`. Add a unit test per module:
`XCTAssertEqual(MyPersistent.schema.validationErrors, [])` and assert field names/ids
against the Java source.

## 5. Writing an attribute plugin

```swift
final class TextConverter: AbstractAttributeConverter {
    override func toObject(_ p: [[Persistent]], elementId: Int, attributeId: Int, engine: IEngine) -> Any? {
        (p.first?.first as? TextPersistent)?.value
    }
    override func toPersistents(_ o: Any?, elementId: Int, attributeId: Int, engine: IEngine) -> [[Persistent]] {
        guard let s = o as? String else { return [[]] }        // one list per table, even if empty
        let t = TextPersistent(); t.value = s; return [[t]]    // autoset ids are filled by the engine
    }
}

public final class TextPlugin: AbstractAttributePlugin {
    public override var name: String { "Core" }               // AttributeType.pluginName
    public override var typeName: String { "Text" }
    public override var attributePersistents: [Persistent.Type] { [TextPersistent.self] }
    public override var attributeConverter: AttributeConverter { TextConverter() }
}

public final class SimpleAttributePluginSuit: AttributePluginProvider {
    public override func attributePlugins() -> [AttributePlugin] { [TextPlugin(), /* ... */] }
    public override func systemAttributePlugins() -> [AttributePlugin] { [HierarchicalPlugin()] }
}

// Module entry point, called once from RamusApp / ramus-cli / tests:
public enum RamusAttributesModule {
    public static func register() { PluginRegistry.register(SimpleAttributePluginSuit()) }
}
```

* Providers must return **new plugin instances** on each `plugins()` call (plugins keep the
  engine from `initialize`). Registering the same provider class twice is ignored.
* Non-attribute plugins subclass `AbstractPlugin` (override `name`, delete-status hooks,
  `sequences`, `functionalInterface` + `createFunctionalInterfaceObject`, ...).
* Other `ServiceLoader` kinds (GUI providers, report connections, element load filters):
  `ServiceRegistry.register(obj, as: MyProto.self)`; read with `ServiceRegistry.services(of:)`.
* `PluginFactory(plugins:)` / `PluginFactory(providers:)` indexes plugins, converters and the
  `persistentRegistry` (Java class name -> Swift type, used by the .rsf reader).
* Always override `name`, `typeName`, `attributeConverter` (they trap if not overridden).

## 6. Listeners

```swift
final class MyView: ElementAttributeListener {
    func attributeChanged(_ e: AttributeEvent) { ... }
}
engine.addElementAttributeListener(view, qualifier: q)       // engine retains `view` strongly
let l = QualifierAdapter(qualifierUpdated: { e in ... })      // closure style
engine.addQualifierListener(l)
```
Removal is by identity; remove what you add (avoid retain cycles: capture `[weak self]`).
Gotcha: protocol default methods are statically dispatched — if a *subclass* of your
conformer adds e.g. `elementDeleted`, declare it in the conforming class first (or subclass
the `*Adapter` classes, whose methods are `open`).

## 7. Opening documents, engine stack, threading

```swift
PluginRegistry.register(SimpleAttributePluginSuit())        // every module, once at start
let doc = try RamusDocument.open(url: url)                  // .rsf (or YAML project, see below)
let doc2 = RamusDocument.new()                              // empty model
let engine = doc.engine                                     // TransactionalEngine: Engine & Journaled
engine.startUserTransaction(); /* edits */ engine.commitUserTransaction()   // one undo step
engine.undoUserTransaction(); engine.redoUserTransaction()
try doc.save()  /  try doc.save(to: url)  /  try doc.rsfData()
doc.close()                                                 // deletes the session directory
for s in RamusDocument.recoverableSessions() { let d = try RamusDocument.recover(session: s) }
```
Options: `providers:` (default `PluginRegistry.providers`), `ignoreFileVersion:` (open files
that list plugins you don't have; their tables are preserved verbatim on save),
`session:` (default true: streams + journals in `FileIEngineImpl.sessionsPath/<id>`, crash
recovery; false: all in memory, undo via `MemoryJournalFactory`), `cached:` (adds `CachedEngine`).

The stack (same as Java `MemoryDatabase`):
```
FileIEngineImpl   storage (in-memory tables = Java's H2 schema), .rsf read/write, streams
  -> JournaledEngine   typed values, events, journal (undo/redo, recovery)
     -> [CachedEngine]  read cache, re-dispatches events
        -> TransactionalEngine  (Engine + Journaled; plugin functional interfaces)
```
Plugins are initialized with the JournaledEngine (or CachedEngine); `"Core"/"PluginList"` and
`"Core"/"PluginFactory"` plugin properties are set. `doc.storage` is the `FileIEngineImpl`
(`database` = raw tables, `persistentFactory`, `accessor`), `doc.journaledEngine` the journal.

Engines are **not thread-safe** and not `@MainActor`: confine an engine stack to one thread
(the UI's main thread; the server: one queue per session). Events are delivered synchronously.
Access-rule violations that Java threw as RuntimeException are logged to stderr and the
operation is skipped (no crash).

Hooks other modules install:
* `IEngineImpl.formulaDependencyResolver` (RamusEval): formula text -> `[(elementId, attributeId)]`;
  needed so `dependences(...)` works (Java parsed formulas inside the storage).
* `FileIEngineImpl.projectFormat` (Format, `YamlProjectFormat.install()`): YAML project open/save.

Sessions: `doc.close()` deletes its session directory; `RamusDocument.purgeStaleSessions()`
(call at app start, after offering `recoverableSessions()`) removes unlocked leftovers
without journal data.

Reference queries (Java plugins ran SQL via `IEngineImpl.getTemplate()`): reach the storage
with `engine.delegate as? IEngineImpl` (Java: `instanceof IEngineImpl`) and use the indexed
`persistentRows(table: "other_elements", column: "other_element", in: ids)` or
`elementReferences(table:referenceColumn:ownerColumn:elementIds:)` (= the delete-warning
join, ordered by qualifier, attribute, element name). `PropertiesXml.loadOrdered` keeps
file order.

Unit tests: `RamusDocument.new(providers: [MyProvider()], session: false)` gives a full
journaled engine with undo; see `Tests/RamusCoreTests/JournalTests.swift`.

## 8. Status and known deviations from Java

Everything is implemented (no PHASE-B stubs left). Deviations:
* `.rsf` writer matches Java's XML (column order/types, H2 1.3 type names, ORDER BY,
  escaping, ISO dates, hex binaries, entry names/order, 1980-06-01 entry time); ZIP
  compression bytes differ (ZIPFoundation deflate).
* Tables of unregistered plugins (from `persistents.xml`) are kept and re-written; Java dropped them.
* Streams of a session-less `FileIEngineImpl` are kept in memory (Java dropped them).
* `CachedEngine.deleteBranch` deletes the branch (Java called `deleteAttribute`, a bug);
  `clearCache` always clears; `attributes()` is sorted by name.
* Creating a branch inside an open user transaction no longer traps.
* `Qualifier.attributes` never contains placeholders for deleted attributes (Java: `null`).
* `JournaledEngine.setBinaryAttribute` is journaled (Java threw "not supported").
* `elementCount(qualifierId:)` counts live elements of the active branch (Java's SQL also
  counted deleted rows).
* Non-optional `String` persistent fields remember SQL NULL (`Persistent.nullTextFields`) so
  NULL cells round-trip; optional properties are still preferred.
