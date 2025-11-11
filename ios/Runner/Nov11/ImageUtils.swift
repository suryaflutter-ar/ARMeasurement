//
//  ImageUtils.swift
//  Runner
//
//  Created by Apple on 08/11/25.
//
import UIKit
import CoreImage

// Global helper — available anywhere in the project
func imageFromBuffer(_ buffer: CVPixelBuffer) -> UIImage? {
    let ciImage = CIImage(cvPixelBuffer: buffer)
    let context = CIContext(options: [CIContextOption.useSoftwareRenderer: false])
    guard let cgImage = context.createCGImage(ciImage, from: ciImage.extent) else { return nil }
    return UIImage(cgImage: cgImage)
}

