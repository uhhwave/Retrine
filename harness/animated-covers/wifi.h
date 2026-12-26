#import <Network/Network.h>
#import "Core/SGPrefs.h"
#import "Redesigned/Kit/SGRRestingCovers.h"

static void (^pathChanged)(nw_path_t);
static BOOL wifi;
void CoverFixtureWifi(BOOL active) {
    wifi = active;
    pathChanged(nil);
}
extern BOOL CoverFixtureHomeEnabled;
#define SGFlag(key, fallback) ([key isEqual:SGRKeyRestingCovers] ? CoverFixtureHomeEnabled : SGFlag(key, fallback))
#define nw_path_monitor_set_update_handler(monitor, ...) (pathChanged = [(__VA_ARGS__) copy])
#define nw_path_monitor_start(monitor) ((void)0)
#define nw_path_get_status(path) nw_path_status_satisfied
#define nw_path_is_expensive(path) NO
#define nw_path_uses_interface_type(path, type) (wifi ? (type) == nw_interface_type_wifi : (type) == nw_interface_type_cellular)
