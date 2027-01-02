// UINavigationItem.TitleAlignment, which Xcode's SDK has and that of the command line tools lacks (the iOS 17 libraries are built with those).
@import UIKit;
typedef NS_ENUM(NSInteger, UINavigationItemTitleAlignment) {
    UINavigationItemTitleAlignmentAutomatic = 0, UINavigationItemTitleAlignmentLeading, UINavigationItemTitleAlignmentCenter
};
