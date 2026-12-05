import QtQml

QtObject {
  property string path: ""
  property bool watchChanges: false
  property bool printErrors: false
  property bool atomicWrites: false
  signal loaded()
  signal loadFailed()
  signal fileChanged()
  function text() { return "" }
  function setText(t) {}
  function reload() {}
}
