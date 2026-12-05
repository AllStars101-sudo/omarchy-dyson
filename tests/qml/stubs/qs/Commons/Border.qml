pragma Singleton
import QtQuick

QtObject {
  function controlSpec(state, fg, ac) { return { state: state, color: ac } }
  function flat(c, w) { return { color: c, width: w } }
  function none() { return null }
}
