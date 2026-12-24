//
//  MLLongLog.h
//  monalxmpp
//
//  isaCloud: log longo para depuração. Fica LIGADO por padrão (chave IsaCloudLogLongo no defaultsDB do grupo de apps,
//  padrão YES; quem desligou na mão continua desligado); a tela de Depuração liga e desliga. Quando ligado, cada processo
//  (app e extensão de notificação) grava um segundo log em texto puro, filtrado e sem texto de mensagens, em
//  <grupo>/Library/logs-long/{app,appex}/ (arquivos de 25 MB, até 10 arquivos ou 250 MB por pasta, rotação a cada 24 h;
//  cerca de 500 MB somando app e extensões). O rawlog continua igual.
//  Vale a partir da próxima abertura do app (o log é configurado no início de cada processo).
//

#import <Foundation/Foundation.h>

@class DDFileLogger;

NS_ASSUME_NONNULL_BEGIN

@interface MLLongLog : NSObject

//isaCloud: YES when the owner turned the long log on in the debug screen (IsaCloudLogLongo)
+(BOOL) isEnabled;

//isaCloud: called once at the end of configureLogging in each process; does nothing when the long log is off
+(void) startIfEnabled;

//isaCloud C50: the long log file logger of this process, nil when the long log is off
+(DDFileLogger* _Nullable) fileLogger;

//isaCloud: replaces what could carry message content in a log line with "[redacted N]" (N = number of characters):
//the content of the body, subject, password, token and html elements (the tags and their attributes stay), the
//fragment of aesgcm links (the key of the file), token attributes, and the text of the lines that print a message
//(Decrypted:, notification manager, preview, shared text). Other lines are returned unchanged.
+(NSString*) isaCloudRedactedText:(NSString*) text;

//isaCloud: joins the long logs of app and extension from the last `hours` hours (plus the newest file of each),
//writes them to one plain file in NSTemporaryDirectory() and returns it gzipped. nil when there is no file.
+(NSURL* _Nullable) exportForHours:(NSInteger) hours;

//isaCloud: the size in bytes, before the gzip, of the files that exportForHours would join; 0 when there is no file
+(unsigned long long) sizeForHours:(NSInteger) hours;

@end

NS_ASSUME_NONNULL_END
