import SwiftUI
import UniformTypeIdentifiers

private struct LogDocument:Transferable {
    let report:String
    static var transferRepresentation:some TransferRepresentation {
        DataRepresentation(exportedContentType:.utf8PlainText){ file in
            Data(file.report.utf8)
        }.suggestedFileName("RustWave-log.txt")
    }
}
struct ShareLog:View {
    var snapshot:String?=nil
    var body:some View {
        ShareLink(item:LogDocument(report:snapshot ?? Diagnostics.shared.text()),preview:SharePreview("RustWave-log.txt")){
            Label("Поделиться логом",systemImage:"square.and.arrow.up")
        }
    }
}
struct LogView:View {
    @LocalState private var report=Diagnostics.shared.text()
    @LocalState private var confirm=false
    var body:some View {
        List {
            Section {
                ShareLog(snapshot:report)
                Button("Обновить",systemImage:"arrow.clockwise"){report=Diagnostics.shared.text()}
                Button("Очистить лог",systemImage:"trash",role:.destructive){confirm=true}
            }footer:{
                Text("Повторите ошибку, обновите лог и прикрепите TXT к сообщению в чате. Можно скопировать текст ниже. В логе до 180 событий, версия iOS, время и коды ошибок. Ничего не отправляется автоматически.")
            }
            Section("Содержимое файла"){
                Text(report).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
            }
        }.navigationTitle("Лог ошибок").onAppear{report=Diagnostics.shared.text()}
        .confirmationDialog("Очистить лог?",isPresented:$confirm){
            Button("Очистить",role:.destructive){Diagnostics.shared.clear();report=Diagnostics.shared.text()}
        }
    }
}
