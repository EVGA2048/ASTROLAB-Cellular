#include <libusb.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <stdint.h>
static int terminal(const char *s){return strstr(s,"\r\nOK\r\n")||strstr(s,"\r\nERROR\r\n")||strstr(s,"\r\n+CME ERROR:")||strstr(s,"\r\n+CMS ERROR:")||strstr(s,"\r\nNO CARRIER\r\n")||strstr(s,"\r\nBUSY\r\n")||strstr(s,"\r\nNO ANSWER\r\n")||strstr(s,"\r\nNO DIALTONE\r\n");}
int main(int argc,char **argv){
 libusb_context *ctx=NULL; libusb_device_handle *h=NULL; struct libusb_config_descriptor *cfg=NULL;
 int rc=libusb_init(&ctx), claimed=0, epin=0,epout=0, ret=1;
 if(rc<0){fprintf(stderr,"USB: %s\n",libusb_error_name(rc));return 1;}
 libusb_device **list; ssize_t n=libusb_get_device_list(ctx,&list); int count=0;
 if(n<0)goto done;
 for(ssize_t i=0;i<n;i++){struct libusb_device_descriptor d;if(!libusb_get_device_descriptor(list[i],&d)&&d.idVendor==0x2c7c&&d.idProduct==0x0900)count++;}
 libusb_free_device_list(list,1);
 if(count!=1){fprintf(stderr,count?"Multiple matching modems; connect only one.\n":"RM500U not detected.\n");goto done;}
 h=libusb_open_device_with_vid_pid(ctx,0x2c7c,0x0900);if(!h){fprintf(stderr,"Cannot open USB device.\n");goto done;}
 rc=libusb_get_active_config_descriptor(libusb_get_device(h),&cfg);if(rc<0)goto fail;
 for(int i=0;i<cfg->bNumInterfaces;i++)for(int a=0;a<cfg->interface[i].num_altsetting;a++){
 const struct libusb_interface_descriptor *d=&cfg->interface[i].altsetting[a];
 if(d->bInterfaceNumber!=4||d->bInterfaceClass!=255||d->bAlternateSetting!=0)continue;
 for(int j=0;j<d->bNumEndpoints;j++){const struct libusb_endpoint_descriptor *e=&d->endpoint[j];if((e->bmAttributes&3)==2){if(e->bEndpointAddress&128)epin=e->bEndpointAddress;else epout=e->bEndpointAddress;}}
 }
 if(!epin||!epout){fprintf(stderr,"AT interface 4 not available.\n");goto done;}
 rc=libusb_claim_interface(h,4);if(rc<0)goto fail;claimed=1;
 int textmode=argc==3 && !strcmp(argv[1],"--sms-text");
 int sms=argc==3 && (!strcmp(argv[1],"--sms")||textmode);
 for(int i=sms?2:1;i<argc;i++){
 char send[4096],result[65536]={0};int len=0,actual=0;
 if(strlen(argv[i])>4000||strchr(argv[i],'\r')||strchr(argv[i],'\n')){fprintf(stderr,"Invalid command.\n");goto done;}
 snprintf(send,sizeof(send),"%s\r",argv[i]);
 // Drain stale input before each request, without resetting or detaching other interfaces.
 unsigned char stale[4096];for(int j=0;j<5;j++){rc=libusb_bulk_transfer(h,epin,stale,sizeof(stale),&actual,30);if(rc<0)break;}
 rc=libusb_bulk_transfer(h,epout,(unsigned char*)send,(int)strlen(send),&actual,1500);
 if(rc<0)goto fail;
 int submitted=0;
 for(int j=0;j<(sms?360:120)&&len<(int)sizeof(result)-4097;j++){
 actual=0;rc=libusb_bulk_transfer(h,epin,(unsigned char*)result+len,4096,&actual,250);
 if(actual>0){len+=actual;result[len]=0;if(terminal(result))break;
 if(sms&&!submitted&&strstr(result,"\r\n>")){
 char pdu[1024]; if(!fgets(pdu,sizeof(pdu)-2,stdin)){fprintf(stderr,"Missing SMS data.\n");goto done;}
 size_t z=strcspn(pdu,"\r\n");if(!z||(!textmode&&(z%2||strspn(pdu,"0123456789ABCDEFabcdef")<z))){fprintf(stderr,"Invalid SMS PDU.\n");goto done;}
 pdu[z++]=26;rc=libusb_bulk_transfer(h,epout,(unsigned char*)pdu,(int)z,&actual,2000);if(rc<0)goto fail;submitted=1;
 }}
 if(rc<0&&rc!=LIBUSB_ERROR_TIMEOUT){fprintf(stderr,"USB read: %s\n",libusb_error_name(rc));break;}
 }
 printf("<<<%d>>>\n%s\n",sms?0:i-1,result);fflush(stdout);
 if(!terminal(result)){if(sms&&!submitted){unsigned char esc=27;libusb_bulk_transfer(h,epout,&esc,1,&actual,500);}fprintf(stderr,"AT response incomplete for request %d.\n",i);goto done;}
 }
 ret=0;goto done;
 fail:fprintf(stderr,"USB: %s\n",libusb_error_name(rc));
 done:if(claimed)libusb_release_interface(h,4);if(cfg)libusb_free_config_descriptor(cfg);if(h)libusb_close(h);libusb_exit(ctx);return ret;
}
