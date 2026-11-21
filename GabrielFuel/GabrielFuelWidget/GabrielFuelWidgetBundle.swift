//
//  GabrielFuelWidgetBundle.swift
//  GabrielFuelWidget
//
//  Created by Gabriel Felberbauer on 25.05.26.
//

import WidgetKit
import SwiftUI

@main
struct GabrielFuelWidgetBundle: WidgetBundle {
    var body: some Widget {
        GabrielFuelWidget()
        GabrielFuelStepsWidget()
        GabrielFuelFastingWidget()
        FastingLiveActivity()
    }
}
