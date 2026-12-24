import UIKit
import SwiftUI

private func writeResult(_ value:String) {
 let url=FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent("result.log")
 let old=(try? String(contentsOf:url,encoding:.utf8)) ?? ""
 do { try (old+value+"\n").write(to:url,atomically:true,encoding:.utf8) }
 catch { fputs("FAIL: result.log: \(error)\n",stderr); exit(1) }
}

private func failFixture(_ reason:String,line:Int = #line) -> Never {
 let message="FAIL: SettingsFixture.swift:\(line) \(reason)"
 fputs(message+"\n",stderr)
 writeResult(message)
 exit(1)
}

private func check(_ condition:Bool,_ reason:String = "check failed",line:Int = #line) {
 if !condition { failFixture(reason,line:line) }
}

private final class ReusingSettingsTable: UITableView {
 var recycled: UITableViewCell?
 override func dequeueReusableCell(withIdentifier identifier: String) -> UITableViewCell? {
  recycled ?? super.dequeueReusableCell(withIdentifier:identifier)
 }
}

private struct LabelRow: View {
 let title: String
 let subtitle: String?
 let icon: String
 let color: Color
 var body: some View {
  HStack(spacing:14) {
   Image(systemName:icon).font(.system(size:15,weight:.semibold)).foregroundStyle(.white)
    .frame(width:30,height:30).background(RoundedRectangle(cornerRadius:8).fill(color))
   VStack(alignment:.leading,spacing:2){Text(title).foregroundStyle(.primary);if let subtitle{Text(subtitle).font(.footnote).foregroundStyle(.secondary)}}
   Spacer(minLength:8)
  }.padding(.vertical,2)
 }
}
private struct SettingsRoot: View {
 @State var logging=false
 var body: some View {
  List {
   Section {Text("Developer’s Note...").foregroundStyle(.green)}
   Section {LabelRow(title:"Поддержать проект",subtitle:"Ваш вклад помогает обновлять этот твик и…",icon:"cup.and.saucer.fill",color:.red)}
   Section(header:Text("Устранение неполадок"),footer:Text("Включите ведение журнала, затем экспортируйте или очистите журнал.")) {
    Toggle("Журнал отладки",isOn:$logging)
    LabelRow(title:"Export Debug Log",subtitle:nil,icon:"square.and.arrow.up",color:.blue)
    LabelRow(title:"Clear Debug Log",subtitle:nil,icon:"trash.fill",color:.gray)
   }
   Section(header:Text("Сброс"),footer:Text("Оба действия закроют приложение по завершении.")) {
    LabelRow(title:"Очистить данные",subtitle:"Очищает кэши",icon:"arrow.counterclockwise",color:.orange)
    LabelRow(title:"Full Reset",subtitle:"Стирает всё и выполняет выход из аккаунта",icon:"exclamationmark.triangle.fill",color:.red)
   }
   Spacer().frame(height:40).listRowBackground(Color.clear).listRowSeparator(.hidden)
  }.listStyle(.insetGrouped).tint(.green).preferredColorScheme(.dark)
 }
}
@objc(SAPFixtureEeveeSettingsViewController)
class FixtureSettings: UIViewController {
 override func viewDidLoad(){
  super.viewDidLoad();title="EeveeSpotify"
  let child=UIHostingController(rootView:AnyView(SettingsRoot()));addChild(child)
  child.view.translatesAutoresizingMaskIntoConstraints=false;view.addSubview(child.view);child.didMove(toParent:self)
  NSLayoutConstraint.activate([child.view.topAnchor.constraint(equalTo:view.topAnchor),child.view.bottomAnchor.constraint(equalTo:view.bottomAnchor),child.view.leadingAnchor.constraint(equalTo:view.leadingAnchor),child.view.trailingAnchor.constraint(equalTo:view.trailingAnchor)])
 }
}
// Mirrors the native SPNavigationController page assertion, including the
// module-qualified Objective-C protocol in Spotify 9.1.88.
class FixtureNavigation:UINavigationController {
 override func pushViewController(_ page:UIViewController,animated:Bool) {
  if ["SAPDownloadsSettings","SAPDetailsSettings"].contains(NSStringFromClass(type(of:page))) {
   for name in ["SPTPageController","_TtP19Tome_PageAttributes17SPTPageController_"] {
    guard let proto=NSProtocolFromString(name) else {failFixture("missing protocol fixture")}
    check(page.conforms(to:proto),"native SPTPageController assertion: "+name)
   }
  }
  super.pushViewController(page,animated:animated)
 }
}
class ChromeHost:UIViewController {
 let nav:UINavigationController
 let mini:UIViewController = {
  guard let type=NSClassFromString("_TtC18NowPlaying_BarImpl27NowPlayingBarViewController") as? UIViewController.Type else {failFixture("missing mini-player fixture")}
  return type.init()
 }()
 let bottom=UILabel()
 init(_ nav:UINavigationController){self.nav=nav;super.init(nibName:nil,bundle:nil)}
 required init?(coder:NSCoder){failFixture("unexpected storyboard initialization")}
 override func viewDidLoad(){
  super.viewDidLoad();view.backgroundColor = .black
  addChild(nav);view.addSubview(nav.view);nav.didMove(toParent:self)
  bottom.text="Главная             Поиск             Медиатека";bottom.textColor = .lightGray;bottom.backgroundColor = .black;bottom.textAlignment = .center;view.addSubview(bottom)
  addChild(mini);view.addSubview(mini.view);mini.didMove(toParent:self)
 }
 override func viewDidLayoutSubviews(){
  super.viewDidLayoutSubviews();nav.view.frame=view.bounds
  mini.view.frame=CGRect(x:8,y:view.bounds.height-146,width:view.bounds.width-16,height:56)
  bottom.frame=CGRect(x:0,y:view.bounds.height-90,width:view.bounds.width,height:90)
 }
}
@main class AppDelegate:UIResponder,UIApplicationDelegate {
 func application(_ application:UIApplication,didFinishLaunchingWithOptions opts:[UIApplication.LaunchOptionsKey:Any]?=nil)->Bool {SAPInstallDownloadSettings();return true}
}
@objc(SAPFixtureSceneDelegate) class SceneDelegate:UIResponder,UIWindowSceneDelegate {
 var window:UIWindow?
 func scene(_ scene:UIScene,willConnectTo session:UISceneSession,options:UIScene.ConnectionOptions) {
  guard let windowScene=scene as? UIWindowScene else{return}
  let window=UIWindow(windowScene:windowScene);self.window=window
  let root=FixtureSettings();root.title="EeveeSpotify";let nav=FixtureNavigation(rootViewController:root)
  let chrome=ChromeHost(nav);window.rootViewController=chrome;window.overrideUserInterfaceStyle = .dark;window.makeKeyAndVisible()
  DispatchQueue.main.asyncAfter(deadline:.now()+1.5){
   let lists=root.view.subviews.flatMap{self.descendants($0)}.compactMap{$0 as? UIScrollView}
   guard let list=lists.first(where:{$0 is UICollectionView}),let entry=lists.first(where:{$0.accessibilityIdentifier=="SpotifyTrackDownloadsSection"}) as? UITableView else {failFixture("NO_ENTRY")}
   list.setContentOffset(CGPoint(x:0,y:max(-list.adjustedContentInset.top,list.contentSize.height-list.bounds.height+list.adjustedContentInset.bottom)),animated:false)
   DispatchQueue.main.asyncAfter(deadline:.now()+0.7){
    self.capture("root-settings")
    let cellRect=entry.convert(entry.rectForRow(at:IndexPath(row:1,section:0)),to:window)
    let miniTop=chrome.mini.view.convert(chrome.mini.view.bounds,to:window).minY
    writeResult("root last row bottom=\(cellRect.maxY); mini top=\(miniTop)")
    check(cellRect.maxY<=miniTop-10,"root row under mini-player")
    if let cv=list as? UICollectionView, let footer=cv.collectionViewLayout.layoutAttributesForSupplementaryView(ofKind:UICollectionView.elementKindSectionFooter,at:IndexPath(item:0,section:3)) {
     let gap=entry.frame.minY-footer.frame.maxY;writeResult("entry-to-reset-footer gap=\(gap)");check(abs(gap)<1,"entry separated by spacer")
    }
    let rect=entry.convert(entry.bounds,to:window)
    writeResult("entry frame=\(rect); contentSize=\(list.contentSize); inset=\(list.contentInset); roots=\(root.children.count)")
    entry.delegate?.tableView?(entry,didSelectRowAt:IndexPath(row:0,section:0))
    DispatchQueue.main.asyncAfter(deadline:.now()+0.8){
     self.capture("downloads-top")
     guard let page=nav.topViewController as? UITableViewController else{failFixture("missing download page")}
     check(page.tableView.numberOfSections==4)
     check(page.tableView.numberOfRows(inSection:1)==3,"quota/license/device rows missing")
     guard let source=page.tableView.dataSource else {failFixture("missing download data source")}
     let modeCell=source.tableView(page.tableView,cellForRowAt:IndexPath(row:0,section:1))
     check((modeCell.contentConfiguration as? UIListContentConfiguration)?.text=="Configured request mode","selected mode must not be presented as verified execution")
     check(!modeCell.isUserInteractionEnabled,"mode 0 must be read-only")
     guard let originalSnapshot=page.value(forKey:"snapshot") as? [String:Any] else {failFixture("missing snapshot")}
     var modeOneSnapshot=originalSnapshot
     modeOneSnapshot["key_request_mode"]=["configured_mode":1,"restore_zero_supported":false,"mode_one_confirmed":true,"configuration_source":"verified_direct_instruction"]
     page.setValue(modeOneSnapshot,forKey:"snapshot")
     let modeOneCell=source.tableView(page.tableView,cellForRowAt:IndexPath(row:0,section:1))
     check((modeOneCell.accessoryView as? UILabel)?.text=="1")
     check((modeOneCell.accessoryView as? UILabel)?.textColor==UIColor.systemRed,"mode 1 must remain red")
     check(!modeOneCell.isUserInteractionEnabled,"mode 1 must not enable mode selection")
     page.setValue(originalSnapshot,forKey:"snapshot")
     let reuseTable=ReusingSettingsTable(frame:.zero,style:.insetGrouped)
     let disabled=source.tableView(reuseTable,cellForRowAt:IndexPath(row:0,section:1))
     check(!disabled.isUserInteractionEnabled)
     reuseTable.recycled=disabled
     for _ in 0..<3 {for (section,row) in [(0,0),(0,1),(1,2),(1,1),(2,0),(2,1),(2,2),(3,0),(3,1)] {
      let action=source.tableView(reuseTable,cellForRowAt:IndexPath(row:row,section:section))
      check(action === disabled && action.isUserInteractionEnabled && action.selectionStyle == .default,"recycled read-only mode cell disabled an action")
     }}
     writeResult("PASS: every action remains tappable after repeated reuse of the disabled mode row")
     let modeFooter=source.tableView?(page.tableView,titleForFooterInSection:1) ?? ""
     check(!modeFooter.contains("5 licenses = up to 5 devices with offline music."))
     check(!modeFooter.lowercased().contains("recovery"))
     let refreshCell=source.tableView(page.tableView,cellForRowAt:IndexPath(row:1,section:1))
     check((refreshCell.contentConfiguration as? UIListContentConfiguration)?.text=="Refresh quotas and licenses")
     for (row,title) in [(2,"Offline devices")] {
      let cell=source.tableView(page.tableView,cellForRowAt:IndexPath(row:row,section:1))
      check((cell.contentConfiguration as? UIListContentConfiguration)?.text==title)
     }
     check(page.title=="Pixie Download Manager","Pixie must remain in English")
     for section in 0..<page.tableView.numberOfSections {for row in 0..<page.tableView.numberOfRows(inSection:section) {
      let cell=source.tableView(page.tableView,cellForRowAt:IndexPath(row:row,section:section))
      if let content=cell.contentConfiguration as? UIListContentConfiguration {
       check(!(content.text ?? "").contains("WAV"),"WAV row still present")
       check(!(content.text ?? "").contains("Заглушить") && !(content.text ?? "").contains("Mute audio"),"mute row still present")
       check(!(content.text ?? "").contains("Export") && !(content.text ?? "").contains("Send log"),"duplicate log export row")
      }
     }}
     page.tableView.scrollToRow(at:IndexPath(row:0,section:2),at:.middle,animated:false)
     DispatchQueue.main.asyncAfter(deadline:.now()+0.5){
      let togglePath=IndexPath(row:0,section:2)
      if let toggle=page.tableView.cellForRow(at:togglePath)?.accessoryView as? UISwitch {
       check(!toggle.isOn,"diagnostics must default off")
       toggle.isOn=true;toggle.sendActions(for:.valueChanged)
       check((page.tableView.cellForRow(at:togglePath)?.accessoryView as? UISwitch)?.isOn == true)
       if let current=page.tableView.cellForRow(at:togglePath)?.accessoryView as? UISwitch {current.isOn=false;current.sendActions(for:.valueChanged)}
       check((page.tableView.cellForRow(at:togglePath)?.accessoryView as? UISwitch)?.isOn == false)
       writeResult("PASS: legacy and module-qualified native page protocols; diagnostics switch defaults OFF and toggles ON/OFF")
      } else {failFixture("diagnostics switch not visible")}

      page.tableView.setContentOffset(CGPoint(x:0,y:max(0,page.tableView.contentSize.height-page.tableView.bounds.height+page.tableView.adjustedContentInset.bottom)),animated:false)
      page.tableView.layoutIfNeeded()
      self.capture("downloads-bottom")
      let last=page.tableView.convert(page.tableView.rectForRow(at:IndexPath(row:1,section:3)),to:window)
      writeResult("downloads last row bottom=\(last.maxY); mini top=\(miniTop); inset=\(page.tableView.contentInset)")
      check(last.maxY<=miniTop-10,"downloads row under mini-player")
      page.tableView.delegate?.tableView?(page.tableView,didSelectRowAt:IndexPath(row:1,section:2))
      DispatchQueue.main.asyncAfter(deadline:.now()+0.7){
       self.capture("diagnostics")
       guard let details=nav.topViewController as? UITableViewController, let diagnostics=details.tableView.dataSource else {failFixture("missing diagnostics page or data source")}
       check(details.title=="Audio diagnostics" && details.tableView.numberOfRows(inSection:1)==8)
       let labels=["Downloaded","Downloading","Waiting","Paused","Errors","Limit reached","Not downloaded","Expired"]
       for row in 0..<8 {
        let cell=diagnostics.tableView(details.tableView,cellForRowAt:IndexPath(row:row,section:1))
        check(cell.textLabel?.text==labels[row] && cell.detailTextLabel?.text != "Unavailable")
       }
       details.tableView.scrollToRow(at:IndexPath(row:0,section:1),at:.top,animated:false)
       details.tableView.layoutIfNeeded();self.capture("diagnostics-status")
       func inspectManager(_ remaining:Int) {
        nav.popToViewController(page,animated:false)
        page.tableView.delegate?.tableView?(page.tableView,didSelectRowAt:IndexPath(row:2,section:1))
        DispatchQueue.main.asyncAfter(deadline:.now()+0.5) {
         guard let devices=nav.topViewController as? UITableViewController else {failFixture("missing device page")}
         devices.loadViewIfNeeded()
         check(devices.title=="Offline devices" && devices.tableView.numberOfRows(inSection:0)==2,"device route did not finish")
         check(devices.tableView.style == .insetGrouped && devices.tableView.numberOfSections==3)
         for (section,title) in ["Devices","iPhone (current)","Source checks"].enumerated() {
          check(devices.tableView.dataSource?.tableView?(devices.tableView,titleForHeaderInSection:section)==title,"offline section order changed")
         }
         check(devices.tableView.numberOfRows(inSection:1)==1 && devices.tableView.numberOfRows(inSection:2)==3)
         guard let deviceSource=devices.tableView.dataSource else {failFixture("missing device data source")}
         let old=deviceSource.tableView(devices.tableView,cellForRowAt:IndexPath(row:0,section:0))
         let other=deviceSource.tableView(devices.tableView,cellForRowAt:IndexPath(row:1,section:0))
         guard let originalPlan=devices.value(forKey:"plan") as? [String:Any],
               let fullRecords=originalPlan["devices"] as? [[String:Any]] else {failFixture("missing device plan")}
         check(fullRecords.count==4 && fullRecords.first?["selection_token"] as? String == "historical-token","presentation filter changed the original plan")
         func activeRecords() -> [[String:Any]] {
          guard let records=devices.value(forKey:"devices") as? [[String:Any]] else {failFixture("missing active devices")}
          return records
         }
         let enabledRecords=activeRecords()
         check(enabledRecords.compactMap{$0["selection_token"] as? String} == ["old-token","other-token"],"filtered rows lost original order or selection tokens")
         check(enabledRecords.allSatisfy{($0["offline_enabled"] as? Bool)==true},"inactive record leaked into device list")
         guard let inactiveCurrent=devices.value(forKey:"currentDevice") as? [String:Any] else {failFixture("missing current device")}
         check(inactiveCurrent["device_id"] as? String == "this-device" && inactiveCurrent["offline_enabled"] as? Bool == false,"filter changed current-device identity or status")
         let enable=deviceSource.tableView(devices.tableView,cellForRowAt:IndexPath(row:0,section:1))
         check(enable.isUserInteractionEnabled && (enable.contentConfiguration as? UIListContentConfiguration)?.text == "Enable offline on this device","hidden inactive current record lost its separate enable action")
         for cell in [old,other] {
          guard let content=cell.contentConfiguration as? UIListContentConfiguration else {failFixture("missing native device content")}
          check(content.image==nil && content.imageProperties.reservedLayoutSize.width==0,"device has an icon tile")
          check(content.text=="iPhone" && content.secondaryText?.contains("Device ")==true,"duplicate device names lost identifying details")
          check(cell.backgroundColor==UIColor.secondarySystemGroupedBackground && cell.accessoryType == .none)
         }
         check(old.accessoryView==nil && other.accessoryView==nil,"a different active iPhone was marked as this device")
         for row in 0..<2 {
          let trailing=devices.tableView.delegate?.tableView?(devices.tableView,trailingSwipeActionsConfigurationForRowAt:IndexPath(row:row,section:0))
          check(trailing?.actions.first?.title=="Remove" && trailing?.actions.first?.style == .destructive && trailing?.performsFirstActionWithFullSwipe==false)
          check(devices.tableView.delegate?.tableView?(devices.tableView,leadingSwipeActionsConfigurationForRowAt:IndexPath(row:row,section:0)) == nil,"enabled row offered an enable swipe")
         }
         check(devices.tableView.delegate?.tableView?(devices.tableView,trailingSwipeActionsConfigurationForRowAt:IndexPath(row:2,section:0)) == nil,"hidden historical row offered Remove")
         var emptyPlan=originalPlan
         emptyPlan["devices"]=fullRecords.map { record -> [String:Any] in var disabled=record;disabled["offline_enabled"]=false;return disabled }
         devices.setValue(emptyPlan,forKey:"plan");devices.tableView.reloadData()
         check(activeRecords().isEmpty && devices.tableView.numberOfRows(inSection:0)==1,"empty active list did not show one placeholder")
         let placeholder=deviceSource.tableView(devices.tableView,cellForRowAt:IndexPath(row:0,section:0))
         check(placeholder.textLabel?.text=="No offline-enabled devices")
         check(devices.tableView.delegate?.tableView?(devices.tableView,trailingSwipeActionsConfigurationForRowAt:IndexPath(row:0,section:0)) == nil,"placeholder offered Remove")
         check(devices.tableView.delegate?.tableView?(devices.tableView,leadingSwipeActionsConfigurationForRowAt:IndexPath(row:0,section:0)) == nil,"placeholder offered an enable swipe")
         var currentEnabledPlan=originalPlan
         currentEnabledPlan["devices"]=fullRecords.map { record -> [String:Any] in
          var updated=record;if (record["is_current_device"] as? Bool)==true {updated["offline_enabled"]=true};return updated
         }
         devices.setValue(currentEnabledPlan,forKey:"plan");devices.tableView.reloadData()
         check(activeRecords().compactMap{$0["selection_token"] as? String} == ["old-token","current-token","other-token"])
         for row in 0..<3 {
          let cell=deviceSource.tableView(devices.tableView,cellForRowAt:IndexPath(row:row,section:0))
          if row==1 {
           check((cell.contentConfiguration as? UIListContentConfiguration)?.text=="iPhone (current)" && cell.accessibilityLabel=="iPhone (current)","exact current-device name marker lost")
          } else {check((cell.contentConfiguration as? UIListContentConfiguration)?.text=="iPhone","current marker matched an iPhone name instead of its exact identity")}
          check(cell.accessoryView==nil,"current marker should be part of the name")
         }
         var unknownCurrentPlan=originalPlan
         unknownCurrentPlan["devices"]=fullRecords.map { record -> [String:Any] in var unknown=record;unknown["is_current_device"]=false;return unknown }
         devices.setValue(unknownCurrentPlan,forKey:"plan");devices.tableView.reloadData()
         check(devices.tableView.dataSource?.tableView?(devices.tableView,titleForHeaderInSection:1)=="Current device","unknown identity received a current marker")
         let unknownEnable=deviceSource.tableView(devices.tableView,cellForRowAt:IndexPath(row:0,section:1))
         check(!unknownEnable.isUserInteractionEnabled,"unknown current identity offered enable")
         devices.setValue(originalPlan,forKey:"plan");devices.tableView.reloadData()
         check(activeRecords().compactMap{$0["selection_token"] as? String} == ["old-token","other-token"],"restoring the plan left stale visible records")
         if remaining>1 {inspectManager(remaining-1);return}
         devices.view.layoutIfNeeded();self.capture("offline-devices")
         devices.tableView.setContentOffset(CGPoint(x:0,y:max(0,devices.tableView.contentSize.height-devices.tableView.bounds.height+devices.tableView.adjustedContentInset.bottom)),animated:false)
         devices.tableView.layoutIfNeeded()
         let enableRect=devices.tableView.convert(devices.tableView.rectForRow(at:IndexPath(row:0,section:1)),to:window)
         check(enableRect.maxY<=miniTop-10,"device enable row under mini-player")
         self.capture("offline-devices-bottom")
         func exerciseEnable(_ times:Int) {
          devices.tableView.delegate?.tableView?(devices.tableView,didSelectRowAt:IndexPath(row:0,section:1))
          DispatchQueue.main.asyncAfter(deadline:.now()+0.4) {
           let disabled=deviceSource.tableView(devices.tableView,cellForRowAt:IndexPath(row:0,section:1))
           check(!disabled.isUserInteractionEnabled,"mismatched source enabled mutation")
           check(devices.tableView.delegate?.tableView?(devices.tableView,trailingSwipeActionsConfigurationForRowAt:IndexPath(row:0,section:0)) == nil,"mismatch offered swipe")
           devices.presentedViewController?.dismiss(animated:false)
           if let refresh=devices.navigationItem.rightBarButtonItem,let action=refresh.action,let target=refresh.target as? NSObject {target.perform(action)}
           let enabled=deviceSource.tableView(devices.tableView,cellForRowAt:IndexPath(row:0,section:1))
           check(enabled.isUserInteractionEnabled,"failed completion left device manager busy")
           if times>1 {DispatchQueue.main.asyncAfter(deadline:.now()+0.2){exerciseEnable(times-1)};return}
           writeResult("PASS: repeated enable error completion clears busy state; source mismatch blocks mutations until refresh")
           writeResult("PASS: status counts inside Audio diagnostics; repeated offline manager navigation; active-only device rows preserve order and tokens; full plan and inactive current identity retained; empty active placeholder has no Remove; exact current name marker for enabled/disabled identity; no marker or enable for unknown identity; guarded Remove without full swipe; no enable swipes")
           writeResult("PASS: entry spacing, mini-player clearance, navigation and native pages rendered")
          }
         }
         exerciseEnable(3)
        }
       }
       inspectManager(3)
      }
     }
    }
   }
  }
 }
 func descendants(_ view:UIView)->[UIView]{[view]+view.subviews.flatMap{descendants($0)}}
 func capture(_ name:String){guard let w=window else{return};let image=UIGraphicsImageRenderer(bounds:w.bounds).image{_ in w.drawHierarchy(in:w.bounds,afterScreenUpdates:true)};try? image.pngData()?.write(to:FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0].appendingPathComponent(name+".png"))}
}
