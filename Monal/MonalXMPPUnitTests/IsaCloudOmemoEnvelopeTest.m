//
//  IsaCloudOmemoEnvelopeTest.m
//  MonalXMPPUnitTests
//
//  isaCloud: contagem das chaves do envelope OMEMO usada pela proteção contra mensagem sem chaves
//  (MLOMEMO encryptMessage:withMessage:toContact:). O build 155 contava com find:@"header/key", que não acha nada
//  num envelope montado localmente, e recusou toda mensagem cifrada (18/12/2026). Aqui o envelope é montado na mesma
//  ordem de -[MLOMEMO encryptString:toDeviceids:]: as chaves entram no header antes de o header entrar no encrypted.
//

#import <Foundation/Foundation.h>
#import <XCTest/XCTest.h>
#import <monalxmpp/MLXMLNode.h>
#import <monalxmpp/MLOMEMO.h>

@interface IsaCloudOmemoEnvelopeTest : XCTestCase
@end

@implementation IsaCloudOmemoEnvelopeTest

//mesma montagem de encryptString:toDeviceids: (payload, header com iv, chaves no header, header no encrypted)
-(MLXMLNode*) envelopeWithKeyRids:(NSArray<NSNumber*>*) rids
{
    MLXMLNode* encrypted = [[MLXMLNode alloc] initWithElement:@"encrypted" andNamespace:@"eu.siacs.conversations.axolotl"];
    [encrypted addChildNode:[[MLXMLNode alloc] initWithElement:@"payload" andData:@"cGF5bG9hZA=="]];
    MLXMLNode* header = [[MLXMLNode alloc] initWithElement:@"header" withAttributes:@{
        @"sid": @"1897514526",
    } andChildren:@[
        [[MLXMLNode alloc] initWithElement:@"iv" andData:@"aXY="],
    ] andData:nil];
    for(NSNumber* rid in rids)
        [header addChildNode:[[MLXMLNode alloc] initWithElement:@"key" withAttributes:@{
            @"rid": [NSString stringWithFormat:@"%@", rid],
            @"prekey": @"0",
        } andChildren:@[] andData:@"a2V5"]];
    [encrypted addChildNode:header];
    return encrypted;
}

-(void) testCountsKeysOfOtherAndOwnDevices
{
    NSSet<NSNumber*>* own = [NSSet setWithArray:@[@1897514526, @80130453]];
    MLXMLNode* envelope = [self envelopeWithKeyRids:@[@600937318, @80130453, @4294967295]];
    NSUInteger ownCount = 99;
    NSUInteger others = [MLOMEMO isaCloudCountKeysInEnvelope:envelope ownDevices:own keysForOwnDevices:&ownCount];
    XCTAssertEqual(others, 2u, @"chaves de devices do destino (inclusive rid acima de INT32_MAX)");
    XCTAssertEqual(ownCount, 1u, @"chave de outro device nosso");
}

-(void) testOnlyOwnDeviceKeysCountAsNoneForOthers
{
    NSSet<NSNumber*>* own = [NSSet setWithArray:@[@1897514526, @80130453]];
    MLXMLNode* envelope = [self envelopeWithKeyRids:@[@80130453]];
    NSUInteger ownCount = 0;
    XCTAssertEqual([MLOMEMO isaCloudCountKeysInEnvelope:envelope ownDevices:own keysForOwnDevices:&ownCount], 0u);
    XCTAssertEqual(ownCount, 1u);
}

-(void) testEnvelopeWithoutKeys
{
    MLXMLNode* envelope = [self envelopeWithKeyRids:@[]];
    NSUInteger ownCount = 99;
    XCTAssertEqual([MLOMEMO isaCloudCountKeysInEnvelope:envelope ownDevices:[NSSet set] keysForOwnDevices:&ownCount], 0u);
    XCTAssertEqual(ownCount, 0u);
    XCTAssertEqual([MLOMEMO isaCloudCountKeysInEnvelope:envelope ownDevices:[NSSet set] keysForOwnDevices:NULL], 0u, @"sem ponteiro para as nossas");
}

//a armadilha do build 155: a consulta por caminho não acha as chaves do envelope montado localmente.
//Se um dia passar a achar (mudança no MLXMLNode do Monal), este teste avisa; a contagem acima continua valendo.
-(void) testQueryPathDoesNotSeeLocallyBuiltKeys
{
    MLXMLNode* envelope = [self envelopeWithKeyRids:@[@600937318, @80130453]];
    XCTAssertEqual([envelope find:@"header/key"].count, 0u, @"find:@\"header/key\" não vê as chaves: por isso a contagem percorre os filhos");
    XCTAssertEqual([MLOMEMO isaCloudCountKeysInEnvelope:envelope ownDevices:[NSSet set] keysForOwnDevices:NULL], 2u);
}

@end
