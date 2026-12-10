# OpenLIMS for iOS

A SwiftUI starter for tracking lab samples on an iPhone. The app opens with six fictional sample records. Search by name, sample ID, or material, and filter by status. Tap a record to see its details and update its status. Use the plus button to register a sample.

## Run in Xcode

1. On a Mac with Xcode 16 or later, open `OpenLIMS.xcodeproj`.
2. Select the **OpenLIMS** scheme and an iPhone simulator running iOS 17 or later.
3. Press **⌘R** to build and run.

To run on a physical iPhone, select your development team in **Signing & Capabilities** and set a unique bundle identifier in place of `com.example.openlims`.

## Data

The app saves demo records and changes to a JSON file in its local Application Support directory. Removing the app clears that data. This version has no server connection or sign-in, so each installation has its own records.

`Sample.swift` defines the demo data model. `SampleStore.swift` owns sample queries and persistence. The views interact with that store, which is the starting point for a future OpenLIMS API integration.
