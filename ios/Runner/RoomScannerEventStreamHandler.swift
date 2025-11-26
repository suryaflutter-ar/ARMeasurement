//
//  RoomScannerEventStreamHandler.swift
//  Runner
//
//  Dedicated stream handler for the optional RoomScanner pipeline.
//

import Foundation
import Flutter

@available(iOS 13.0, *)
final class RoomScannerEventStreamHandler: NSObject, FlutterStreamHandler {
  private var eventSink: FlutterEventSink?
  weak var controller: RoomScannerController?
  
  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    eventSink = events
    controller?.setEventSink(events)
    return nil
  }
  
  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    controller?.setEventSink(nil)
    eventSink = nil
    return nil
  }
  
  func attachController(_ controller: RoomScannerController) {
    self.controller = controller
    if let eventSink {
      controller.setEventSink(eventSink)
    }
  }
}


