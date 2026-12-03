import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:pdfrx/pdfrx.dart';

/// Encoded preview page, independent of the native PDF document lifetime.
class SchoolPdfPreviewPage {
  const SchoolPdfPreviewPage({required this.png,required this.page,required this.count,required this.landscape});
  final Uint8List png;
  final int page,count;
  final bool landscape;
}
typedef SchoolPdfPreviewLoader=Future<SchoolPdfPreviewPage> Function(Uint8List bytes,int page);

Future<PdfDocument> openSchoolPdf(Uint8List bytes)async{
  await pdfrxFlutterInitialize(dismissPdfiumWasmWarnings:true);
  return PdfDocument.openData(bytes,useProgressiveLoading:false,allowDataOwnershipTransfer:false);
}

/// Only the requested page is rendered. All native resources belong to this
/// operation, not to a viewer widget that may be removed during rendering.
Future<SchoolPdfPreviewPage> loadSchoolPdfPreview(Uint8List bytes,int requestedPage)async{
  final document=await openSchoolPdf(bytes);
  try{
    final count=document.pages.length;
    if(count==0)throw StateError('The PDF has no pages.');
    final number=requestedPage.clamp(1,count).toInt();
    final page=document.pages[number-1];
    final scale=1400/(page.width>page.height?page.width:page.height);
    final width=(page.width*scale).round().clamp(1,1400).toInt();
    final height=(page.height*scale).round().clamp(1,1400).toInt();
    final rendered=await page.render(width:width,height:height,fullWidth:width.toDouble(),
      fullHeight:height.toDouble(),backgroundColor:0xffffffff);
    if(rendered==null)throw StateError('Could not render page $number.');
    late final Uint8List pixels;
    final imageWidth=rendered.width,imageHeight=rendered.height;
    try{pixels=Uint8List.fromList(rendered.pixels);}finally{rendered.dispose();}
    final buffer=await ui.ImmutableBuffer.fromUint8List(pixels);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try{
      descriptor=ui.ImageDescriptor.raw(buffer,width:imageWidth,height:imageHeight,pixelFormat:ui.PixelFormat.bgra8888);
      codec=await descriptor.instantiateCodec();
      image=(await codec.getNextFrame()).image;
      final data=await image.toByteData(format:ui.ImageByteFormat.png);
      if(data==null)throw StateError('Could not encode the preview page.');
      return SchoolPdfPreviewPage(png:Uint8List.fromList(data.buffer.asUint8List(data.offsetInBytes,data.lengthInBytes)),
        page:number,count:count,landscape:page.width>page.height);
    }finally{
      image?.dispose();codec?.dispose();descriptor?.dispose();buffer.dispose();
    }
  }finally{await document.dispose();}
}
