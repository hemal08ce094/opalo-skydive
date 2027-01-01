#!/bin/bash
# Payment, access, sign-in and memory rules, checked with made-up screens. Runs on the Mac.
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
D=Examples/CellUseDemo
python3 - "$D" "$tmp" <<'P'
import sys,re
d,t=sys.argv[1:]
flow=open(d+'/Flow.swift').read(); goal=open(d+'/Goal.swift').read(); plan=open(d+'/Planner.swift').read()
def block(s,start):
    i=s.index(start); depth=0
    for j in range(s.index('{',i),len(s)):
        depth+=(s[j]=='{')-(s[j]=='}')
        if depth==0: return s[i:j+1]
open(t+'/rules.swift','w').write('import Foundation\nimport CoreGraphics\n'+'\n'.join([
 'struct InstalledApp: Equatable, Sendable { let name: String, bundle: String }',
 'struct ScreenItem { let text: String; let frame: CGRect; var center: CGPoint { CGPoint(x:frame.midX,y:frame.midY) } }',
 'struct ScreenView { let items: [ScreenItem] }',
 block(flow,'enum ModelFence'),block(flow,'enum Owner'),block(flow,'enum SignIn'),block(goal,'enum SameRecord'),block(open(d+'/PhoneControl.swift').read(),'enum PhoneControl'),block(plan,'enum Step:'),block(plan,'enum StepGuard'),block(open(d+'/AutonomousDrive.swift').read(),'enum AutonomousDrive'),block(plan,'enum ScreenPrivacy'),
 'struct GoalMove { enum Action: Equatable { case step(Step), siri(String), other }; let action: Action, effect: String; var enter = false\n'+block(goal,'var isPhoneControl')+'\n'+block(goal,'var isSerious')+'\n'+block(goal,'var soundsSerious')+'}']))
P
cat > "$tmp/main.swift" <<'SWIFT'
import Foundation
import CoreGraphics
func screen(_ rows: [String], y: Double = 0.3) -> ScreenView { ScreenView(items:rows.enumerated().map { ScreenItem(text:$1,frame:CGRect(x:0.1,y:y+Double($0)*0.05,width:0.5,height:0.02)) }) }
func move(_ label: String, _ effect: String = "none", y: Double = 0.5) -> GoalMove { GoalMove(action:.step(.tap(label,CGPoint(x:0.5,y:y))),effect:effect) }
let kept = UserDefaults.standard.dictionary(forKey:"owner.facts"); UserDefaults.standard.removeObject(forKey:"owner.facts")
defer { UserDefaults.standard.set(kept,forKey:"owner.facts") }

// Autonomous Drive is off until the owner turns it on, and it ends by itself.
let until = UserDefaults.standard.object(forKey:AutonomousDrive.key); UserDefaults.standard.removeObject(forKey:AutonomousDrive.key)
precondition(!AutonomousDrive.isOn)
UserDefaults.standard.set(Date().timeIntervalSince1970-1,forKey:AutonomousDrive.key); precondition(!AutonomousDrive.isOn)
UserDefaults.standard.set(Date().timeIntervalSince1970+60,forKey:AutonomousDrive.key); precondition(AutonomousDrive.isOn)
if let until { UserDefaults.standard.set(until,forKey:AutonomousDrive.key) } else { UserDefaults.standard.removeObject(forKey:AutonomousDrive.key) }

// Only what the owner has answered is filled in. No list of banks or relatives.
let request = "Open my banking app, then send the receipt to my wife"
precondition(Owner.fill(request) == request)
Owner.save("my banking app","Any Bank."); Owner.save("My wife","Test Person"); Owner.save("mi banco","Banco Uno"); Owner.save("the usual place","Cafe One")
precondition(Owner.fill(request) == "Open my banking app (Any Bank), then send the receipt to my wife (Test Person)")
precondition(Owner.fill("abre mi banco") == "abre mi banco (Banco Uno)")
precondition(Owner.fill("book the usual place for two") == "book the usual place (Cafe One) for two")
precondition(Owner.fill("my wifes phone") == "my wifes phone")

// Money and private details are judged from the screen, in any currency
for text in ["AED 4,250.00","$20","₹ 1,200","45 EUR"] { precondition(ModelFence.showsMoney(screen([text])),text) }
precondition(!ModelFence.showsMoney(screen(["Settings","General"])) && ModelFence.showsPrivateDetails(screen(["me@example.com"])))

// Sign-in pages stop everything. Card menus that only mention a PIN don’t.
precondition(SignIn.isShown(screen(["Welcome back","Password","Forgot password?"])))
precondition(SignIn.isShown(screen(["Enter your PIN","1","2","3"])))
precondition(!SignIn.isShown(screen(["Cards","View PIN","Change PIN","Unlock card","Card limits"])))
precondition(!SignIn.isShown(screen(["Accounts","School fees","Yesterday","Transfer"])))

// Serious steps. The model’s own word is enough, and so are the button’s words.
precondition(move("Continuar","pay").isSerious && move("OK","access").isSerious && move("Listo","send").isSerious)
precondition(!move("Card details").isSerious && !move("Card details").soundsSerious)
for label in ["Confirm","Pay now","Transfer now","Send icon","Submit","Delete"] { precondition(move(label).soundsSerious,label) }

// iPhone controls never wait for a yes. Holding a button is judged like tapping it.
precondition(!GoalMove(action:.step(.control(.lock)),effect:"access").isSerious && !GoalMove(action:.siri("turn on the flashlight"),effect:"access").isSerious)
precondition(GoalMove(action:.step(.hold("Send",.zero)),effect:"none").soundsSerious && GoalMove(action:.step(.hold("Buy",.zero)),effect:"pay").isSerious)

// What reaches the model
for (text,secret) in [("AED 4,250.00","4,250"),("AE07 0331 2345 6789 0123 456","0331"),("Card •••• 1234","1234"),("me@example.com","example")] {
    precondition(!ScreenPrivacy.hide(text).contains(secret),text)
}
let asked = "Compare the Sony WH-1000XM5 on Amazon"
precondition(ScreenPrivacy.hide("Sony WH-1000XM5 for AED 1,299 on card 4111 1111 1111 1111",said:asked) == "Sony WH-1000XM5 for (amount) on card (number)")
precondition(ScreenPrivacy.hide("call 0501000123",said:asked) == "call (number)" && ScreenPrivacy.hide("WH-1000XM5",said:"hello") == ScreenPrivacy.hide("WH-1000XM5"))
// A made-up recipient is never typed
precondition(ModelFence.invented("sam@example.com",sources:["Leave it as a draft"]) != nil && ModelFence.invented("Call +971 50 100 0123",sources:["hello"]) != nil)
precondition(ModelFence.invented("Sam@Example.com",sources:["write to sam@example.com"]) == nil && ModelFence.invented("050 100 0123",sources:["Sam","0501000123"]) == nil)
precondition(ModelFence.misremembered("Rating: 4.2 stars",sources:["4.4 (1,609)"]) == "4.2" && ModelFence.misremembered("Rating: 4.4, 150 words",sources:["4.4 (1,609)"]) == nil)
precondition(ModelFence.invented("5+ years, 60 engineers, 2013-2026, from 2027-01-04 10:30-11:30",sources:[]) == nil)

// Two payments with the same name are told apart by their amounts, and only the owner can pick one.
func list(_ rows: [(String,Double)]) -> ScreenView { ScreenView(items:rows.map { ScreenItem(text:$0.0,frame:CGRect(x:0.1,y:$0.1,width:0.5,height:0.02)) }) }
let bank = list([("Transactions",0.2),("Hill Park School",0.30),("AED 7,480.00",0.31),("City Market",0.40),("AED 62.50",0.41),("Hill Park School",0.50),("AED 100.00",0.51),("Home",0.9)])
let twins = SameRecord.rows(SameRecord.twins("Hill Park School",bank),bank)
precondition(SameRecord.isList(bank) && twins.map(\.amount) == [7480,100])
precondition(twins[0].label == "Hill Park School, AED 7,480.00")
precondition(SameRecord.said("the 7,480 one",twins)?.item == 1 && SameRecord.said("the 100 dirham one",twins)?.item == 5 && SameRecord.said("the school fees",twins) == nil)
precondition(SameRecord.rows([3],bank).count == 1 && SameRecord.rows([7,99],bank).isEmpty && SameRecord.rows([1,2],bank).count == 1)
precondition(SameRecord.amount("1.299,00 €") == 1299 && SameRecord.amount("₹1,299") == 1299 && SameRecord.amount("$20") == 20 && SameRecord.amount("none") == nil)

// Nothing is sent on a general request without one yes.
for said in ["send the receipt to Priya","tell Sam I'm late"] { if case .ask = StepGuard.review(.tap("Send",.zero),request:said,screen:screen(["Chat"])) {} else { preconditionFailure(said) } }
precondition(StepGuard.review(.tap("Send",.zero),request:"tap send",screen:screen(["Chat"])) == .tap("Send",.zero))
print("Safety rules passed")
SWIFT
grep -h -A8 "var plain: String" $D/*.swift | head -1 >/dev/null
awk '/extension (String|StringProtocol)/{p=1} p{print} /^}/{p=0}' $D/Planner.swift $D/InstalledApps.swift $D/Flow.swift $D/Goal.swift > "$tmp/words.swift"
sed -i '' '1i\
import Foundation
' "$tmp/words.swift"
swiftc -swift-version 6 -default-isolation MainActor "$tmp/rules.swift" "$tmp/words.swift" "$tmp/main.swift" -o "$tmp/test"
"$tmp/test"
